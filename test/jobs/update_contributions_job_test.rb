require "test_helper"
require "webmock/minitest"

class UpdateContributionsJobTest < ActiveJob::TestCase
  setup do
    WebMock.disable_net_connect!(allow_localhost: true)
    User.singleton_class.send(:define_method, :sleep) { |_| }
    Setting.instance.update!(github_api_token: "token")
    @user = users(:user_with_testimonial)
    @user.update_columns(contributions_synced_at: 1.day.ago, contribution_score_today: 99)
    @user.merged_pull_requests.create!(contributed_repository: contributed_repositories(:popular_gem),
      number: 1, merged_at: 3.days.ago)
  end

  teardown do
    User.singleton_class.send(:remove_method, :sleep)
    WebMock.reset!
    WebMock.allow_net_connect!
  end

  test "rescores and records synced users even when GitHub fails" do
    stub_request(:post, User::GithubSyncable::GITHUB_GRAPHQL_ENDPOINT).to_return(status: 500)

    UpdateContributionsJob.perform_now

    assert_equal [ 5.0, 0.0 ], @user.reload.values_at(:contribution_score, :contribution_score_today)
    assert_equal 5.0, @user.contribution_snapshots.sole.score
  end

  test "only the nightly run recounts who led the most days" do
    stub_request(:post, User::GithubSyncable::GITHUB_GRAPHQL_ENDPOINT).to_return(status: 500)
    StarSnapshot.delete_all
    @user.projects.first.star_snapshots.create!(recorded_on: 30.days.ago.to_date, stars: 1)

    UpdateContributionsJob.perform_now(@user.id)
    assert_equal 0, @user.reload.trending_days_count

    UpdateContributionsJob.perform_now
    assert_equal 1, @user.reload.trending_days_count
  end

  test "signing in fetches contributions for a user who has none yet" do
    stub_request(:get, %r{api\.github\.com/users/}).to_return(status: 200, body: "[]")

    assert_enqueued_with(job: UpdateContributionsJob) { User.from_omniauth(auth("12345", "newcomer")) }

    @user.update_columns(contributions_synced_at: Time.current)
    assert_no_enqueued_jobs(only: UpdateContributionsJob) { User.from_omniauth(auth(@user.github_id, @user.username)) }
  end

  private

  def auth(uid, nickname)
    OmniAuth::AuthHash.new(
      uid: uid.to_s,
      info: { nickname:, email: nil, image: "https://example.com/a.png" },
      credentials: { token: "token" }
    )
  end
end
