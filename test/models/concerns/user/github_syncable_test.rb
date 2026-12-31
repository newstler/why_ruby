# frozen_string_literal: true

require "test_helper"
require "webmock/minitest"

class User::GithubSyncableTest < ActiveSupport::TestCase
  setup do
    WebMock.disable_net_connect!(allow_localhost: true)
    @user = users(:user_with_testimonial)
    @user.update_columns(username: "octocat")
  end

  teardown do
    WebMock.reset!
    WebMock.allow_net_connect!
  end

  # Skip the exponential backoff so tests run fast.
  setup { User.singleton_class.send(:define_method, :sleep) { |_| } }
  teardown { User.singleton_class.send(:remove_method, :sleep) }

  test "batch_sync_github_data! retries on EOFError and succeeds on second attempt" do
    stub_request(:post, User::GithubSyncable::GITHUB_GRAPHQL_ENDPOINT)
      .to_raise(EOFError.new("end of file reached"))
      .then.to_return(
        status: 200,
        body: {
          data: {
            user_0: { login: "octocat", databaseId: 900001, name: "The Octocat", email: nil, bio: nil, company: nil, websiteUrl: nil, twitterUsername: nil, location: nil, avatarUrl: "https://example.com/a.png" },
            repos_0: { nodes: [] }
          }
        }.to_json
      )

    result = User.batch_sync_github_data!([ @user ], api_token: "token")

    assert_equal 1, result[:updated], result[:errors].inspect
    assert_equal 0, result[:failed]
  end

  test "batch_sync_github_data! returns a network error after exhausting retries" do
    stub_request(:post, User::GithubSyncable::GITHUB_GRAPHQL_ENDPOINT)
      .to_raise(EOFError.new("end of file reached"))

    result = User.batch_sync_github_data!([ @user ], api_token: "token")

    assert_equal 0, result[:updated]
    assert_equal 1, result[:failed]
    assert_match(/EOFError/, result[:errors].first.to_s)
  end

  test "batch_sync_github_data! preserves existing bio when GitHub returns nil" do
    @user.update_columns(bio: "Loves Ruby since 2005")

    stub_graphql_user(bio: nil)

    result = User.batch_sync_github_data!([ @user ], api_token: "token")

    assert_equal 1, result[:updated], result[:errors].inspect
    assert_equal "Loves Ruby since 2005", @user.reload.bio
  end

  test "batch_sync_github_data! preserves existing bio when GitHub returns empty string" do
    @user.update_columns(bio: "Loves Ruby since 2005")

    stub_graphql_user(bio: "")

    result = User.batch_sync_github_data!([ @user ], api_token: "token")

    assert_equal 1, result[:updated], result[:errors].inspect
    assert_equal "Loves Ruby since 2005", @user.reload.bio
  end

  test "batch_sync_github_data! updates bio when GitHub returns a non-blank value" do
    @user.update_columns(bio: "Old bio")

    stub_graphql_user(bio: "Fresh bio from GitHub")

    result = User.batch_sync_github_data!([ @user ], api_token: "token")

    assert_equal 1, result[:updated], result[:errors].inspect
    assert_equal "Fresh bio from GitHub", @user.reload.bio
  end

  # GitHub's GraphQL User.email is non-null: a hidden address arrives as "".
  test "batch_sync_github_data! preserves existing email when GitHub returns empty string" do
    @user.update_columns(email: "saved@example.com")

    stub_graphql_user(bio: nil, email: "")

    result = User.batch_sync_github_data!([ @user ], api_token: "token")

    assert_equal 1, result[:updated], result[:errors].inspect
    assert_equal "saved@example.com", @user.reload.email
  end

  test "batch_sync_github_data! updates email when GitHub returns a public one" do
    @user.update_columns(email: "saved@example.com")

    stub_graphql_user(bio: nil, email: "public@example.com")

    result = User.batch_sync_github_data!([ @user ], api_token: "token")

    assert_equal 1, result[:updated], result[:errors].inspect
    assert_equal "public@example.com", @user.reload.email
  end

  [ nil, "" ].each do |blank|
    test "sync_github_data_from_oauth! preserves existing email when auth email is #{blank.inspect}" do
      @user.update_columns(email: "saved@example.com")
      stub_request(:any, /api\.github\.com/).to_return(status: 200, body: { data: {} }.to_json)

      @user.sync_github_data_from_oauth!(oauth_data(email: blank))

      assert_equal "saved@example.com", @user.reload.email
    end
  end

  test "batch_sync_github_data! never replaces an email the user typed" do
    @user.update_columns(email: "typed@example.com", email_set_by_user_at: Time.current)

    stub_graphql_user(bio: nil, email: "public@example.com")
    User.batch_sync_github_data!([ @user ], api_token: "token")

    assert_equal "typed@example.com", @user.reload.email
  end

  test "sync_github_data_from_oauth! never replaces an email the user typed" do
    @user.update_columns(email: "typed@example.com", email_set_by_user_at: Time.current)
    stub_request(:any, /api\.github\.com/).to_return(status: 200, body: { data: {} }.to_json)

    @user.sync_github_data_from_oauth!(oauth_data(email: "primary@example.com"))

    assert_equal "typed@example.com", @user.reload.email
  end

  test "batch_sync_github_data! skips an email another account holds and still syncs the rest" do
    users(:user_without_testimonial).update_columns(email: "public@example.com")
    @user.update_columns(email: "saved@example.com")

    stub_graphql_user(bio: "Fresh bio", email: "Public@example.com")
    result = User.batch_sync_github_data!([ @user ], api_token: "token")

    assert_equal 1, result[:updated], result[:errors].inspect
    assert_equal "saved@example.com", @user.reload.email
    assert_equal "Fresh bio", @user.bio
  end

  test "from_omniauth creates the account without an email another account holds" do
    users(:user_without_testimonial).update_columns(email: "taken@example.com")
    stub_request(:any, /api\.github\.com/).to_return(status: 200, body: { data: {} }.to_json)
    auth = oauth_data(email: "taken@example.com")
    auth.uid = 987_654_321
    auth.info.nickname = "newcomer"

    user = User.from_omniauth(auth)

    assert user.persisted?, user.errors.full_messages.to_sentence
    assert_nil user.email
  end

  test "batch_sync_github_data! follows every page of repositories" do
    stub_request(:post, User::GithubSyncable::GITHUB_GRAPHQL_ENDPOINT)
      .to_return(graphql_response(user_0: profile, repos_0: repository_page("one", cursor: "next")))
      .then.to_return(graphql_response(repos: repository_page("two")))

    result = User.batch_sync_github_data!([ @user ], api_token: "token")

    assert_equal 1, result[:updated], result[:errors].inspect
    assert_equal %w[one two], @user.projects.active.where(name: %w[one two]).pluck(:name).sort
    assert_requested :post, User::GithubSyncable::GITHUB_GRAPHQL_ENDPOINT, times: 2
  end

  test "batch_sync_github_data! archives nothing when a later page fails" do
    before = @user.projects.active.pluck(:id).sort
    stub_request(:post, User::GithubSyncable::GITHUB_GRAPHQL_ENDPOINT)
      .to_return(graphql_response(user_0: profile, repos_0: repository_page("one", cursor: "next")))
      .then.to_return(status: 401, body: "")

    result = User.batch_sync_github_data!([ @user ], api_token: "token")

    assert_equal 1, result[:failed]
    assert_equal before, @user.projects.active.pluck(:id).sort
  end

  test "sync_github_data_from_oauth! reads every page of repositories" do
    repo = ->(name) { { name:, html_url: "https://github.com/octocat/#{name}", language: "Ruby", stargazers_count: 1 } }
    stub_request(:get, /users\/octocat\/repos.*[?&]page=1\b/).to_return(body: Array.new(100) { repo.call("r#{_1}") }.to_json)
    stub_request(:get, /users\/octocat\/repos.*[?&]page=2\b/).to_return(body: [ repo.call("last") ].to_json)

    @user.sync_github_data_from_oauth!(oauth_data(email: nil))

    assert_equal 101, @user.reload.github_repos_count
  end

  test "sign-in keeps archived and non-Ruby repositories out of the projects" do
    old = @user.projects.create!(name: "old", github_url: "https://github.com/octocat/old", archived: true)
    repo = ->(name, language: "Ruby", archived: false) do
      { name:, language:, archived:, fork: false, description: "Rails things", stargazers_count: 1,
        html_url: "https://github.com/octocat/#{name}", forks_count: 0, size: 1, topics: [], pushed_at: nil }
    end
    stub_request(:get, /api\.github\.com\/users/).to_return(status: 200, body: [
      repo.("live"), repo.("old", archived: true), repo.("ancient", archived: true), repo.("rails-ui", language: "CSS")
    ].to_json)

    @user.sync_github_data_from_oauth!(oauth_data(email: nil))

    assert old.reload.archived
    assert_equal [ "live" ], @user.projects.active.where(name: %w[live old ancient rails-ui]).pluck(:name)
  end

  test "batch_sync_github_data! reports network failures instead of raising" do
    [ Errno::ETIMEDOUT, Errno::ENETUNREACH, Errno::EHOSTUNREACH, Net::HTTPBadResponse ].each do |error|
      stub_request(:post, User::GithubSyncable::GITHUB_GRAPHQL_ENDPOINT).to_raise(error)

      result = User.batch_sync_github_data!([ @user ], api_token: "token")

      assert_equal 1, result[:failed], error.name
      assert_match error.name, result[:errors].first
    end
  end

  test "batch_sync_github_data! leaves a member alone when their login belongs to another account" do
    stub_request(:post, User::GithubSyncable::GITHUB_GRAPHQL_ENDPOINT)
      .to_return(graphql_response(user_0: profile.merge(databaseId: 999, name: "Stranger"), repos_0: repository_page("theirs")))

    result = User.batch_sync_github_data!([ @user ], api_token: "token")

    assert_equal 1, result[:failed]
    assert_not_equal "Stranger", @user.reload.name
    assert_not @user.projects.exists?(name: "theirs")
  end

  private

  def profile
    { login: "octocat", databaseId: 900001, name: "The Octocat", email: nil, avatarUrl: "https://example.com/a.png" }
  end

  def repository_page(name, cursor: nil)
    { pageInfo: { hasNextPage: cursor.present?, endCursor: cursor },
      nodes: [ { name:, url: "https://github.com/octocat/#{name}", stargazerCount: 1 } ] }
  end

  def graphql_response(data)
    { status: 200, body: { data: }.to_json }
  end

  def oauth_data(email:)
    OmniAuth::AuthHash.new(
      credentials: { token: "token" },
      info: { nickname: "octocat", email: email, image: "https://example.com/a.png" },
      extra: { raw_info: { name: "The Octocat" } }
    )
  end

  def stub_graphql_user(bio:, email: nil)
    stub_request(:post, User::GithubSyncable::GITHUB_GRAPHQL_ENDPOINT).to_return(
      status: 200,
      body: {
        data: {
          user_0: { login: "octocat", databaseId: 900001, name: "The Octocat", email: email, bio: bio, company: nil, websiteUrl: nil, twitterUsername: nil, location: nil, avatarUrl: "https://example.com/a.png" },
          repos_0: { nodes: [] }
        }
      }.to_json
    )
  end
end
