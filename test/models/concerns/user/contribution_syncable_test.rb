require "test_helper"
require "webmock/minitest"

class User::ContributionSyncableTest < ActiveSupport::TestCase
  ENDPOINT = User::GithubSyncable::GITHUB_GRAPHQL_ENDPOINT

  setup do
    WebMock.disable_net_connect!(allow_localhost: true)
    User.singleton_class.send(:define_method, :sleep) { |_| }
    @user = users(:user_with_testimonial)
    @requests = []
  end

  teardown do
    User.singleton_class.send(:remove_method, :sleep)
    WebMock.reset!
    WebMock.allow_net_connect!
  end

  test "the first sync stores every page of merged pull requests" do
    stub_graphql do |body|
      after = body.dig("variables", "after")
      after ? search_result([ pull_request(2) ], count: 2) : search_result([ pull_request(1) ], count: 2, cursor: "page2")
    end

    result = sync

    assert_equal({ updated: 1, failed: 0, errors: [] }, result)
    assert_equal [ 1, 2 ], @user.merged_pull_requests.order(:number).pluck(:number)
    assert_equal "org/gem", @user.merged_pull_requests.first.contributed_repository.name_with_owner
    assert_not_nil @user.reload.contributions_synced_at
    assert_includes @requests.first.dig("variables", "q"), "author:rubyist1 is:pr is:merged is:public -user:rubyist1 created:"
  end

  test "later syncs ask for merges since the last one and add no duplicates" do
    stub_graphql { search_result([ pull_request(1) ]) }
    sync
    @user.update_columns(contributions_synced_at: Time.utc(2026, 12, 20, 3))
    @requests.clear
    stub_graphql { batch_result([ pull_request(1), pull_request(2) ]) }

    sync

    assert_includes @requests.first.dig("variables", "q0"), "merged:>=2026-12-19T03:00:00Z"
    assert_equal [ 1, 2 ], @user.merged_pull_requests.order(:number).pluck(:number)
  end

  test "a failed request keeps the data and the last sync time" do
    synced_at = Time.utc(2026, 12, 20, 3)
    @user.update_columns(contributions_synced_at: synced_at)
    stub_request(:post, ENDPOINT).to_return(status: 500)

    result = sync

    assert_equal 1, result[:failed]
    assert_equal synced_at, @user.reload.contributions_synced_at
    assert_empty @user.merged_pull_requests
  end

  test "an empty response body counts as a failure" do
    stub_request(:post, ENDPOINT).to_return(status: 200, body: "")

    assert_equal 1, sync[:failed]
    assert_nil @user.reload.contributions_synced_at
  end

  test "more than 1000 results are fetched in halves of the date range" do
    stub_graphql do
      @requests.size == 1 ? search_result([], count: 1500) : search_result([ pull_request(@requests.size) ])
    end

    sync

    ranges = @requests.drop(1).map { _1.dig("variables", "q")[/created:(\S+)/, 1].split("..").map(&:to_date) }
    assert_equal 2, ranges.size
    assert_equal ranges[0][1] + 1, ranges[1][0]
    assert_equal 2, @user.merged_pull_requests.count
  end

  test "without a token nothing is requested" do
    result = User.sync_contributions!([ @user ], api_token: "")

    assert_equal 1, result[:failed]
    assert_not_requested :post, ENDPOINT
  end

  test "refresh updates repositories and drops the ones that are gone or private" do
    popular = contributed_repositories(:popular_gem)
    small = contributed_repositories(:small_gem)
    stub_graphql do |body|
      nodes = body.dig("variables", "ids").map do |id|
        next nil if id == small.github_id

        { id:, nameWithOwner: "bigorg/renamed", description: "New", stargazerCount: 2000, isFork: false,
          isPrivate: false, primaryLanguage: { name: "Ruby" }, pullRequests: { totalCount: 400 } }
      end
      gone = nodes.each_index.select { nodes[_1].nil? }.map { { type: "NOT_FOUND", path: [ "nodes", _1 ] } }
      { data: { nodes: }, errors: gone }
    end

    User.refresh_contributed_repositories!(ContributedRepository.all, api_token: "token")

    assert_equal [ "bigorg/renamed", 2000, 400, true ],
      popular.reload.values_at(:name_with_owner, :stars, :merged_prs_count, :available)
    assert_not small.reload.available
  end

  test "a result GitHub will not show is skipped, on the first sync and later" do
    hidden = { type: "FORBIDDEN", path: [ "search", "nodes", 0 ] }
    stub_graphql { search_result([ nil, pull_request(1) ]).merge(errors: [ hidden ]) }
    assert_equal 1, sync[:updated]

    stub_graphql { batch_result([ nil, pull_request(2) ]).merge(errors: [ hidden.merge(path: [ "u0", "nodes", 0 ]) ]) }
    assert_equal 1, sync[:updated]

    assert_equal [ 1, 2 ], @user.merged_pull_requests.order(:number).pluck(:number)
  end

  test "a login GitHub no longer knows keeps the last sync time" do
    synced_at = Time.utc(2026, 12, 20, 3)
    @user.update_columns(contributions_synced_at: synced_at)
    stub_graphql { batch_result([]).deep_merge(data: { l0: nil }) }

    assert_equal 1, sync[:failed]
    assert_equal synced_at, @user.reload.contributions_synced_at

    @user.update_columns(contributions_synced_at: nil)
    stub_graphql { search_result([]).deep_merge(data: { user: nil }) }

    assert_equal 1, sync[:failed]
    assert_nil @user.reload.contributions_synced_at
  end

  test "a rate limit stops fetching without splitting batches" do
    users = users(:user_with_testimonial, :user_without_testimonial)
    users.each { _1.update_columns(contributions_synced_at: 1.day.ago) }
    stub_graphql { { errors: [ { type: "RATE_LIMITED", message: "API rate limit exceeded" } ] } }

    result = User.sync_contributions!(users, api_token: "token")

    assert_equal 2, result[:failed]
    assert_equal 1, @requests.size
  end

  test "a refused repository refresh stops and reports it" do
    stub_request(:post, ENDPOINT).to_return(status: 403)

    errors = User.refresh_contributed_repositories!(ContributedRepository.all, api_token: "token")

    assert_match(/Stopped refreshing/, errors.sole)
    assert_requested :post, ENDPOINT, times: 1
  end

  test "renaming an account makes the next sync start from the beginning" do
    @user.update_columns(contributions_synced_at: 1.day.ago)

    @user.update!(name: "Same account")
    assert_not_nil @user.contributions_synced_at

    @user.update!(username: "renamed")
    assert_nil @user.reload.contributions_synced_at
  end

  test "renaming an account drops the old login's points of today" do
    @user.update_columns(contributions_synced_at: 1.day.ago, contribution_score_today: 99)

    @user.update!(username: "renamed")

    assert_equal 0, @user.reload.contribution_score_today
  end

  test "network errors outside the usual list count as a failed fetch" do
    [ Errno::ETIMEDOUT, Errno::EHOSTUNREACH, Net::HTTPBadResponse ].each do |error|
      stub_request(:post, ENDPOINT).to_raise(error)

      assert_equal 1, sync[:failed], error.name
    end
  end

  test "an outage stops the run after ten failed requests in a row" do
    60.times { |i| ContributedRepository.create!(github_id: "R_out#{i}", name_with_owner: "out/#{i}") }
    stub_request(:post, ENDPOINT).to_return(status: 503)

    errors = User.refresh_contributed_repositories!(ContributedRepository.all, api_token: "token")

    assert_match(/Stopped refreshing/, errors.last)
    # Ten requests, each with its own retries.
    requests = WebMock::RequestRegistry.instance.requested_signatures.hash.values.sum
    assert_operator requests, :<=, 40
  end

  test "a login that now belongs to somebody else stores nothing" do
    stranger = { login: "rubyist1", databaseId: 999 }
    stub_graphql { search_result([ pull_request(1) ]).deep_merge(data: { user: stranger }) }

    assert_equal 1, sync[:failed]

    @user.update_columns(contributions_synced_at: 1.day.ago)
    stub_graphql { batch_result([ pull_request(2) ]).deep_merge(data: { l0: stranger }) }

    assert_equal 1, sync[:failed]
    assert_empty @user.merged_pull_requests
    assert_includes @requests.last["query"], "databaseId"
  end

  test "a repository GitHub fails to return is reported" do
    stub_graphql do |body|
      { data: { nodes: body.dig("variables", "ids").map { nil } },
        errors: [ { type: "SERVICE_UNAVAILABLE", path: [ "nodes", 0 ], message: "Timed out" } ] }
    end
    repository = contributed_repositories(:popular_gem)

    errors = User.refresh_contributed_repositories!(ContributedRepository.where(id: repository.id), api_token: "token")

    assert_match(/bigorg\/popular-gem.*Timed out/, errors.sole)
    assert repository.reload.available
  end

  test "a first sync refreshes only the repositories of that user" do
    other = ContributedRepository.create!(github_id: "R_elsewhere", name_with_owner: "else/where")
    stub_graphql do |body|
      next search_result([ pull_request(1) ]) if body.dig("variables", "q")

      { data: { nodes: body.dig("variables", "ids").map { nil } } }
    end

    User.update_contributions!(@user.id, api_token: "token")

    assert_equal [ "R_gem" ], @requests.filter_map { _1.dig("variables", "ids") }.flatten
    assert_nil other.reload.refreshed_at
  end

  private

  def sync
    User.sync_contributions!([ @user.reload ], api_token: "token")
  end

  def stub_graphql
    stub_request(:post, ENDPOINT).to_return do |request|
      body = JSON.parse(request.body)
      @requests << body
      { status: 200, body: yield(body).to_json }
    end
  end

  def pull_request(number)
    { number:, mergedAt: "2026-12-28T10:00:00Z", repository: { id: "R_gem", nameWithOwner: "org/gem" } }
  end

  def search(nodes, count: nodes.size, cursor: nil)
    { issueCount: count, pageInfo: { hasNextPage: cursor.present?, endCursor: cursor }, nodes: }
  end

  def search_result(...) = { data: { search: search(...), user: { login: "rubyist1", databaseId: 900001 } } }

  def batch_result(...) = { data: { u0: search(...), l0: { login: "rubyist1", databaseId: 900001 } } }
end
