require "net/http"
require "json"
require "openssl"
require "socket"

module User::GithubSyncable
  extend ActiveSupport::Concern

  GITHUB_GRAPHQL_ENDPOINT = "https://api.github.com/graphql"

  TRANSIENT_NETWORK_ERRORS = [
    Net::OpenTimeout,
    Net::ReadTimeout,
    Net::WriteTimeout,
    EOFError,
    IOError,
    SocketError,
    SystemCallError,
    Net::HTTPBadResponse,
    OpenSSL::SSL::SSLError
  ].freeze

  # What a sync reads of each repository.
  REPOSITORY_PAGE_FIELDS = <<~GRAPHQL
    pageInfo { hasNextPage endCursor }
    nodes {
      ... on Repository {
        name
        description
        stargazerCount
        url
        forks { totalCount }
        diskUsage
        pushedAt
        repositoryTopics(first: 10) { nodes { topic { name } } }
      }
    }
  GRAPHQL

  # Sync from OAuth callback data
  def sync_github_data_from_oauth!(auth_data)
    api_token = auth_data.credentials.token

    if auth_data.extra&.raw_info
      raw_info = auth_data.extra.raw_info
      update!(
        username: auth_data.info.nickname,
        email: email_from_github(auth_data.info.email),
        name: raw_info.name || name,
        bio: raw_info.bio.presence || bio,
        company: raw_info.company,
        website: raw_info.blog.presence || website,
        twitter: raw_info.twitter_username.presence || twitter,
        location: raw_info.location,
        avatar_url: auth_data.info.image
      )
    end

    github_username = auth_data.info.nickname || username
    return unless github_username.present?

    repos = fetch_ruby_repositories(github_username, api_token)
    if repos.present?
      repos.each { |r| r[:github_url] ||= r.delete(:url) }
      self.class.sync_projects!(self, repos)
    end

    update!(github_data_updated_at: Time.current)

    # Assign to company team based on GitHub company field
    Team.find_or_create_for_user!(self)
  rescue => e
    Rails.logger.error "Failed to sync GitHub data for #{username}: #{e.message}"
  end

  class_methods do
    # Batch GraphQL fetch for multiple users
    def batch_sync_github_data!(users, api_token: nil)
      api_token ||= Setting.get(:github_api_token)
      return { updated: 0, failed: users.size, errors: [ "No API token configured" ] } unless api_token.present?

      users_with_usernames = users.select { |u| u.username.present? }
      return { updated: 0, failed: 0, errors: [] } if users_with_usernames.empty?

      query = build_batch_query(users_with_usernames)
      response = github_graphql_request(query, api_token, retries: 2)

      if response[:errors].present? && response[:data].nil?
        error_msg = response[:errors].first.to_s
        if error_msg.match?(/50[234]/) && users_with_usernames.size > 1
          Rails.logger.warn "Batch of #{users_with_usernames.size} failed with #{error_msg}, splitting in half..."
          mid = users_with_usernames.size / 2
          first_half = batch_sync_github_data!(users_with_usernames[0...mid], api_token: api_token)
          sleep(1)
          second_half = batch_sync_github_data!(users_with_usernames[mid..], api_token: api_token)

          return {
            updated: first_half[:updated] + second_half[:updated],
            failed: first_half[:failed] + second_half[:failed],
            errors: first_half[:errors] + second_half[:errors]
          }
        end

        return { updated: 0, failed: users_with_usernames.size, errors: response[:errors] }
      end

      updated = 0
      failed = 0
      errors = []

      users_with_usernames.each_with_index do |user, index|
        user_data = response.dig(:data, :"user_#{index}")
        first_page = response.dig(:data, :"repos_#{index}")

        if user_data.nil?
          failed += 1
          errors << "User #{user.username} not found on GitHub"
          next
        end

        # A login given up can be taken by somebody else.
        if user_data[:databaseId] != user.github_id
          failed += 1
          errors << "Login #{user.username} now belongs to another GitHub account"
          next
        end

        begin
          repositories = all_repositories(user.username, first_page, api_token)
          update_user_from_graphql(user, user_data, repositories)
          Team.find_or_create_for_user!(user)
          updated += 1
        rescue => e
          failed += 1
          errors << "Failed to update #{user.username}: #{e.message}"
          Rails.logger.error "GraphQL batch update error for #{user.username}: #{e.message}"
        end
      end

      { updated: updated, failed: failed, errors: errors }
    end

    def sync_projects!(user, repos_data, force_snapshot: false)
      current_urls = repos_data.map { |r| r[:github_url] || r[:url] }
      user.projects.active.where.not(github_url: current_urls).update_all(archived: true)

      repos_data.each do |repo_data|
        url = repo_data[:github_url] || repo_data[:url]
        project = user.projects.find_or_initialize_by(github_url: url)

        project.assign_attributes(
          name: repo_data[:name],
          description: repo_data[:description],
          stars: repo_data[:stars].to_i,
          forks_count: repo_data[:forks_count].to_i,
          size: repo_data[:size].to_i,
          topics: repo_data[:topics] || [],
          pushed_at: repo_data[:pushed_at].present? ? Time.parse(repo_data[:pushed_at].to_s) : nil,
          archived: false
        )

        project.save!
        project.record_snapshot!(force: force_snapshot)
      end

      visible = user.projects.visible
      gained = Project.preload_stars_gained(visible.to_a).sum(&:stars_gained)
      user.update!(
        github_repos_count: visible.count,
        github_stars_sum: visible.sum(:stars),
        stars_gained: gained
      )
    end

    private

    def github_graphql_request(query, api_token, retries: 3, variables: nil)
      uri = URI(GITHUB_GRAPHQL_ENDPOINT)

      retries.times do |attempt|
        begin
          request = Net::HTTP::Post.new(uri)
          request["Content-Type"] = "application/json"
          request["Authorization"] = "Bearer #{api_token}"
          request.body = { query:, variables: }.compact.to_json

          response = Net::HTTP.start(uri.hostname, uri.port, use_ssl: true) { |http| http.request(request) }

          if response.code == "200"
            return JSON.parse(response.body, symbolize_names: true)
          elsif %w[502 503 504].include?(response.code) && attempt < retries - 1
            sleep(2 ** (attempt + 1))
            next
          else
            return { errors: [ "HTTP #{response.code}: #{response.message}" ] }
          end
        rescue *TRANSIENT_NETWORK_ERRORS => e
          if attempt < retries - 1
            sleep(2 ** (attempt + 1))
            next
          else
            return { errors: [ "Network error: #{e.class}: #{e.message}" ] }
          end
        end
      end
    end

    # One page of a person's own Ruby repositories. GitHub serves 100 a page, 1,000 in all.
    def repository_search(username, after: nil)
      cursor = ", after: #{after.to_json}" if after
      query = "user:#{username} language:Ruby fork:false archived:false sort:updated"

      "search(query: #{query.to_json}, type: REPOSITORY, first: 100#{cursor})"
    end

    # The first page's repositories and those of every page after it. A page that fails
    # raises, because syncing part of the list would archive the rest.
    def all_repositories(username, page, api_token)
      repositories = page&.dig(:nodes).to_a

      while page&.dig(:pageInfo, :hasNextPage)
        search = repository_search(username, after: page.dig(:pageInfo, :endCursor))
        response = github_graphql_request("query { repos: #{search} { #{REPOSITORY_PAGE_FIELDS} } }", api_token)
        page = response.dig(:data, :repos)
        raise "Repository page failed: #{response[:errors]&.first}" unless page

        repositories += page[:nodes]
      end

      repositories
    end

    def build_batch_query(users)
      user_queries = users.each_with_index.map do |user, index|
        <<~GRAPHQL
          user_#{index}: user(login: "#{user.username}") {
            login
            databaseId
            email
            name
            bio
            company
            websiteUrl
            twitterUsername
            location
            avatarUrl
          }
          repos_#{index}: #{repository_search(user.username)} { #{REPOSITORY_PAGE_FIELDS} }
        GRAPHQL
      end.join("\n")

      "query { #{user_queries} }"
    end

    def update_user_from_graphql(user, profile_data, repos_data)
      user.update!(
        username: profile_data[:login],
        email: user.email_from_github(profile_data[:email]),
        name: profile_data[:name] || user.name,
        bio: profile_data[:bio].presence || user.bio,
        company: profile_data[:company],
        website: profile_data[:websiteUrl].presence || user.website,
        twitter: profile_data[:twitterUsername].presence || user.twitter,
        location: profile_data[:location],
        avatar_url: profile_data[:avatarUrl],
        github_data_updated_at: Time.current
      )

      repos = repos_data.map do |repo|
        {
          name: repo[:name],
          description: repo[:description],
          stars: repo[:stargazerCount],
          github_url: repo[:url],
          forks_count: repo.dig(:forks, :totalCount) || 0,
          size: repo[:diskUsage] || 0,
          topics: (repo.dig(:repositoryTopics, :nodes) || []).map { |t| t.dig(:topic, :name) }.compact,
          pushed_at: repo[:pushedAt]
        }
      end

      sync_projects!(user, repos, force_snapshot: true)
    end
  end

  private

  def fetch_ruby_repositories(github_username, api_token)
    repos = fetch_repositories(github_username, api_token)

    # The same repositories the nightly search asks for, or the two syncs undo each other.
    repos.select do |repo|
      repo["language"] == "Ruby" && !repo["fork"] && !repo["archived"]
    end.map do |repo|
      {
        name: repo["name"],
        description: repo["description"],
        stars: repo["stargazers_count"],
        url: repo["html_url"],
        forks_count: repo["forks_count"],
        size: repo["size"],
        topics: repo["topics"] || [],
        pushed_at: repo["pushed_at"]
      }
    end.sort_by { |r| -r[:stars] }
  end

  # Every page of a person's repositories, or none at all if one of them fails.
  def fetch_repositories(github_username, api_token)
    repositories = []

    1.step do |page|
      uri = URI("https://api.github.com/users/#{github_username}/repos?per_page=100&sort=pushed&page=#{page}")
      request = Net::HTTP::Get.new(uri)
      request["Accept"] = "application/vnd.github.v3+json"
      request["Authorization"] = "Bearer #{api_token}" if api_token.present?

      response = Net::HTTP.start(uri.hostname, uri.port, use_ssl: true) { |http| http.request(request) }

      unless response.code == "200"
        Rails.logger.error "GitHub API returned #{response.code} for #{github_username}: #{response.body}"
        return []
      end

      batch = JSON.parse(response.body)
      repositories.concat(batch)
      return repositories if batch.size < 100
    end
  end
end
