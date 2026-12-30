require "test_helper"

class User::StarTrendingTest < ActiveSupport::TestCase
  setup do
    @user = users(:user_with_testimonial)
    @repository = contributed_repositories(:popular_gem) # 1000 stars, 200 merged PRs
    StarSnapshot.delete_all # the fixtures' own history would be added to the sums
    @user.projects.destroy_all
    @project = @user.projects.create!(name: "p", github_url: "https://github.com/x/p", stars: 130)
    { 3 => 100, 2 => 104, 1 => 101, 0 => 111 }.each do |days, stars|
      @project.star_snapshots.create!(recorded_on: days.days.ago.to_date, stars:)
    end
  end

  test "own stars are the day's gains, summed over visible projects, ignoring losses" do
    assert_equal [ 4, 0, 10 ], trend.own.last(3)
    assert_equal User::StarTrending::DAYS, trend.own.size
  end

  test "hidden projects are left out" do
    @project.update!(hidden: true)

    assert_equal 0, trend.own.sum
  end

  test "contributed stars fall on the day the pull request was merged" do
    merge(1, at: 1.day.ago)
    merge(2, at: 1.day.ago)

    assert_equal [ 0, 10.0, 0 ], trend.contributed.last(3)
  end

  test "hidden contributions are left out" do
    merge(1, at: 1.day.ago)
    @user.hide_contribution!(@repository)

    assert_equal 0, trend.contributed.sum
  end

  test "each day goes to whoever earned the most stars on it" do
    other = snapshots_for(users(:user_without_testimonial), { 3 => 10, 2 => 30, 1 => 31, 0 => 32 })
    @user.update_columns(trending_days_count: 9)

    User.count_trending_days!

    # The other wins two days ago (20 to 4) and yesterday (1 to a loss), and loses today (1 to 10).
    assert_equal 1, @user.reload.trending_days_count
    assert_equal 2, other.reload.trending_days_count
  end

  test "a tie goes to whoever has more stars in total, and a day without stars to nobody" do
    other = snapshots_for(users(:user_without_testimonial), { 3 => 10, 2 => 14, 1 => 14, 0 => 14 })
    other.update_columns(github_stars_sum: 1_000_000)

    User.count_trending_days!

    assert_equal 1, other.reload.trending_days_count
    assert_equal 1, @user.reload.trending_days_count
  end

  test "private profiles hold no first places" do
    @user.update_columns(public: false, trending_days_count: 9)

    User.count_trending_days!

    assert_equal 0, @user.reload.trending_days_count
  end

  test "a listing keeps each chart for an hour, and hiding something redraws it" do
    user = users(:user_with_testimonial)
    repository = contributed_repositories(:popular_gem)
    user.merged_pull_requests.create!(contributed_repository: repository, number: 1, merged_at: 2.days.ago)
    previous = Rails.cache
    Rails.cache = ActiveSupport::Cache::MemoryStore.new
    earned = -> { User.listed_daily_stars_earned([ user ]).fetch(user.id).contributed.sum }

    assert_equal 5.0, earned.call

    user.merged_pull_requests.create!(contributed_repository: repository, number: 2, merged_at: 2.days.ago)
    assert_no_queries { assert_equal 5.0, earned.call }

    user.hide_contribution!(repository)
    assert_equal 0, earned.call
  ensure
    Rails.cache = previous
  end

  private

  def snapshots_for(user, stars_by_days_ago)
    user.projects.destroy_all
    project = user.projects.create!(name: "q", github_url: "https://github.com/y/q", stars: 1)
    stars_by_days_ago.each { |days, stars| project.star_snapshots.create!(recorded_on: days.days.ago.to_date, stars:) }
    user
  end

  def trend = User.daily_stars_earned([ @user ]).fetch(@user.id)

  def merge(number, at:)
    @user.merged_pull_requests.create!(contributed_repository: @repository, number:, merged_at: at)
  end
end
