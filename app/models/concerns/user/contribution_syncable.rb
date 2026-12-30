# Fetches merged pull requests in other people's repositories from GitHub's GraphQL API.
module User::ContributionSyncable
  extend ActiveSupport::Concern

  # GitHub search returns at most this many results for one query.
  SEARCH_LIMIT = 1000
  FIRST_PULL_REQUEST_ON = Date.new(2008, 1, 1)
  USERS_PER_QUERY = 10
  REPOSITORIES_PER_QUERY = 50
  # Re-read a day before the last sync, as search indexing can lag behind a merge.
  OVERLAP = 1.day

  # Requests failing back to back, past which GitHub is taken to be down. Splitting one
  # bad batch of repositories down to the culprit takes seven.
  MAX_CONSECUTIVE_FAILURES = 10

  # GitHub refused us altogether: asking again, or for less, would only make it worse.
  Blocked = Class.new(StandardError)

  # Errors on a single search result that will not go away by retrying.
  UNREADABLE_ERRORS = %w[FORBIDDEN NOT_FOUND].freeze

  SEARCH_FIELDS = <<~GRAPHQL.squish
    issueCount pageInfo { hasNextPage endCursor }
    nodes { ... on PullRequest { number mergedAt repository { id nameWithOwner } } }
  GRAPHQL

  REPOSITORIES_QUERY = <<~GRAPHQL.squish
    query($ids: [ID!]!) {
      nodes(ids: $ids) {
        ... on Repository {
          id nameWithOwner description stargazerCount isFork isPrivate
          primaryLanguage { name }
          pullRequests(states: MERGED) { totalCount }
        }
      }
    }
  GRAPHQL

  included do
    # A renamed account is searched under its new login, from the beginning.
    before_update :forget_contribution_sync, if: :will_save_change_to_username?
  end

  class_methods do
    # The nightly update, or one user's first one: fetch, refresh, score and record.
    def update_contributions!(user_id = nil, api_token: Setting.get(:github_api_token), now: Time.current)
      scope = user_id ? where(id: user_id) : where.not(username: [ nil, "" ])
      result = sync_contributions!(scope.to_a, api_token:, now:)

      refresh_started_at = Time.current
      if api_token.present?
        repositories = if user_id
          ContributedRepository.where(refreshed_at: nil,
            id: MergedPullRequest.where(user_id:).select(:contributed_repository_id))
        else
          ContributedRepository.due_for_refresh
        end
        result[:errors] += refresh_contributed_repositories!(repositories, api_token:)
      end

      # Everyone synced at least once is rescored, so yesterday's "today" never lingers.
      scope.where.not(contributions_synced_at: nil).find_each do |user|
        user.recalculate_contributions!(now:)
        user.record_contribution_snapshot!
      rescue ActiveRecord::ActiveRecordError => e
        result[:errors] << "Failed to score #{user.username}: #{e.message}"
      end

      # First places compare everyone, and star history covers every repository,
      # so both belong to the nightly run alone.
      unless user_id
        count_trending_days!
        RepositoryStarSnapshot.record!(refreshed_since: refresh_started_at)
        CommunityProject.count_trending_days!
      end

      result
    end

    def sync_contributions!(users, api_token: Setting.get(:github_api_token), now: Time.current)
      reset_request_failures
      users = users.select { |user| user.username.present? }
      result = { updated: 0, failed: 0, errors: [] }
      return result.merge(failed: users.size, errors: [ "No API token configured" ]) if api_token.blank?

      new_users, known_users = users.partition { |user| user.contributions_synced_at.nil? }

      new_users.each do |user|
        store_contributions(user, fetch_history(user, api_token, now), now, result)
      end

      known_users.each_slice(USERS_PER_QUERY) do |batch|
        fetch_recent(batch, api_token, now).each do |user, pull_requests|
          store_contributions(user, pull_requests, now, result)
        end
      end

      result
    rescue Blocked => e
      result[:failed] = users.size - result[:updated]
      result[:errors] << "Stopped fetching: #{e.message}"
      result
    end

    # Returns the errors, so a partial refresh does not pass for a successful one.
    def refresh_contributed_repositories!(repositories, api_token:)
      reset_request_failures
      errors = []
      # Never-refreshed and stalest first, so an interrupted run still makes progress.
      ids = repositories.order(:refreshed_at).pluck(:id)

      ids.each_slice(REPOSITORIES_PER_QUERY) do |slice|
        refresh_repository_batch(ContributedRepository.where(id: slice).to_a, api_token, errors)
      end

      errors
    rescue Blocked => e
      errors << "Stopped refreshing repositories: #{e.message}"
    end

    private

    def contributions_query(user)
      "author:#{user.username} is:pr is:merged is:public -user:#{user.username}"
    end

    # Every merged pull request of +user+, or nil when GitHub did not return all of them.
    def fetch_history(user, api_token, now, from: FIRST_PULL_REQUEST_ON, to: now.to_date)
      query = "#{contributions_query(user)} created:#{from.iso8601}..#{to.iso8601}"
      page = search_page(user, query, api_token)
      return unless page

      if page[:issueCount] > SEARCH_LIMIT && from < to
        middle = from + (to - from).to_i / 2
        earlier = fetch_history(user, api_token, now, from:, to: middle)
        later = earlier && fetch_history(user, api_token, now, from: middle + 1, to:)
        return later && earlier + later
      end

      remaining_pages(user, query, page, api_token)
    end

    # Pull requests merged since each user's last sync, as { user => nodes or nil }.
    def fetch_recent(users, api_token, now)
      variables = users.each_with_index.to_h { |user, i| [ "q#{i}", recent_query(user) ] }
      users.each_with_index { |user, i| variables["l#{i}"] = user.username }
      declarations = users.each_index.map { |i| "$q#{i}: String!, $l#{i}: String!" }.join(", ")
      fields = users.each_index.map do |i|
        "u#{i}: search(query: $q#{i}, type: ISSUE, first: 100) { #{SEARCH_FIELDS} } l#{i}: user(login: $l#{i}) { login databaseId }"
      end
      response = contributions_request("query(#{declarations}) { #{fields.join(" ")} }", variables, api_token)
      data = response[:data]

      if data.nil?
        return users.index_with(nil) if users.one?

        return users.each_slice((users.size / 2.0).ceil)
          .reduce({}) { |found, half| found.merge(fetch_recent(half, api_token, now)) }
      end

      users.each_with_index.to_h do |user, i|
        page = readable_page(data[:"u#{i}"], response[:errors], "u#{i}")
        nodes =
          if page.nil? || !same_account?(user, data[:"l#{i}"])
            nil
          elsif page[:issueCount] > SEARCH_LIMIT
            fetch_history(user, api_token, now)
          else
            remaining_pages(user, recent_query(user), page, api_token)
          end
        [ user, nodes ]
      end
    end

    def recent_query(user)
      "#{contributions_query(user)} merged:>=#{(user.contributions_synced_at - OVERLAP).utc.iso8601}"
    end

    def remaining_pages(user, query, page, api_token)
      nodes = page[:nodes]

      while page.dig(:pageInfo, :hasNextPage)
        page = search_page(user, query, api_token, after: page.dig(:pageInfo, :endCursor))
        return unless page

        nodes += page[:nodes]
      end

      nodes
    end

    # Searching for a login that no longer exists finds nothing without complaint, and a
    # login given up can be taken by somebody else, so the account is asked for too.
    def search_page(user, query, api_token, after: nil)
      graphql = "query($q: String!, $after: String, $login: String!) { " \
                "search(query: $q, type: ISSUE, first: 100, after: $after) { #{SEARCH_FIELDS} } " \
                "user(login: $login) { login databaseId } }"
      response = contributions_request(graphql, { q: query, after:, login: user.username }, api_token)
      return unless same_account?(user, response.dig(:data, :user))

      readable_page(response.dig(:data, :search), response[:errors], "search")
    end

    def same_account?(user, account)
      account.present? && account[:databaseId] == user.github_id
    end

    # The page without the results GitHub will never let us read, or nil when it
    # failed in a way worth retrying.
    def readable_page(page, errors, key)
      return unless page

      relevant = Array(errors).select { |error| !error.is_a?(Hash) || [ key, nil ].include?(error[:path]&.first) }
      unreadable = relevant.all? do |error|
        error.is_a?(Hash) && UNREADABLE_ERRORS.include?(error[:type]) && error[:path]&.second == "nodes"
      end
      return unless unreadable

      page.merge(nodes: page[:nodes].select { |node| node&.dig(:repository) })
    end

    def contributions_request(query, variables, api_token)
      response = github_graphql_request(query, api_token, variables:)
      refusal = Array(response[:errors]).find { |error| refusal?(error) }
      raise Blocked, refusal.to_s if refusal

      count_request_failures(response)
    rescue JSON::ParserError, SystemCallError, Net::HTTPBadResponse => e
      count_request_failures({ errors: [ "Invalid response from GitHub: #{e.message}" ] })
    end

    def count_request_failures(response)
      return response.tap { reset_request_failures } if response[:data]

      ActiveSupport::IsolatedExecutionState[:contribution_request_failures] += 1
      if ActiveSupport::IsolatedExecutionState[:contribution_request_failures] >= MAX_CONSECUTIVE_FAILURES
        raise Blocked, "#{MAX_CONSECUTIVE_FAILURES} requests in a row failed, last: #{Array(response[:errors]).first}"
      end

      response
    end

    def reset_request_failures
      ActiveSupport::IsolatedExecutionState[:contribution_request_failures] = 0
    end

    # Bad credentials or a rate limit, as an HTTP status or a GraphQL error.
    def refusal?(error)
      return error.to_s.match?(/\AHTTP (401|403|429)/) unless error.is_a?(Hash)

      error[:type] == "RATE_LIMITED" || error[:message].to_s.match?(/rate limit/i)
    end

    def store_contributions(user, pull_requests, synced_at, result)
      if pull_requests.nil?
        result[:failed] += 1
        result[:errors] << "Could not fetch contributions of #{user.username}"
        return
      end

      transaction do
        insert_merged_pull_requests(user, pull_requests)
        user.update_columns(contributions_synced_at: synced_at)
      end
      result[:updated] += 1
    rescue ActiveRecord::ActiveRecordError => e
      result[:failed] += 1
      result[:errors] << "Failed to store contributions of #{user.username}: #{e.message}"
    end

    def insert_merged_pull_requests(user, pull_requests)
      pull_requests.each_slice(1000) do |slice|
        repositories = slice.map { |node| node[:repository] }.uniq { |repository| repository[:id] }
        ContributedRepository.upsert_all(
          repositories.map { |r| { github_id: r[:id], name_with_owner: r[:nameWithOwner] } },
          unique_by: :github_id, update_only: [ :name_with_owner ]
        )
        ids = ContributedRepository.where(github_id: repositories.map { |r| r[:id] }).pluck(:github_id, :id).to_h

        MergedPullRequest.insert_all(
          slice.map do |node|
            { user_id: user.id, contributed_repository_id: ids.fetch(node.dig(:repository, :id)),
              number: node[:number], merged_at: node[:mergedAt] }
          end,
          unique_by: "index_merged_pull_requests_uniqueness"
        )
      end
    end

    def refresh_repository_batch(repositories, api_token, errors)
      response = contributions_request(REPOSITORIES_QUERY, { ids: repositories.map(&:github_id) }, api_token)
      nodes = response.dig(:data, :nodes)

      if nodes.nil?
        if repositories.one?
          errors << "Could not refresh #{repositories.first.name_with_owner}: #{response[:errors]&.first}"
        else
          repositories.each_slice((repositories.size / 2.0).ceil) do |half|
            refresh_repository_batch(half, api_token, errors)
          end
        end
        return
      end

      gone = Array(response[:errors]).filter_map { |error| error[:path]&.last if error[:type] == "NOT_FOUND" }

      repositories.zip(nodes).each_with_index do |(repository, node), index|
        if node
          repository.update!(repository_attributes(node))
        elsif gone.include?(index)
          repository.update!(available: false, refreshed_at: Time.current)
        else
          error = Array(response[:errors]).find { |e| e.is_a?(Hash) && e[:path]&.second == index }
          errors << "Could not refresh #{repository.name_with_owner}: #{error&.dig(:message)}"
        end
      end
    end

    def repository_attributes(node)
      {
        name_with_owner: node[:nameWithOwner],
        description: node[:description],
        language: node.dig(:primaryLanguage, :name),
        stars: node[:stargazerCount],
        merged_prs_count: node.dig(:pullRequests, :totalCount),
        fork: node[:isFork],
        available: !node[:isPrivate],
        refreshed_at: Time.current
      }
    end
  end

  private

  def forget_contribution_sync
    self.contributions_synced_at = nil
    # Nobody rescores an account that is waiting for its first sync.
    self.contribution_score_today = 0
  end
end
