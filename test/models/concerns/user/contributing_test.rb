require "test_helper"

class User::ContributingTest < ActiveSupport::TestCase
  setup do
    @user = users(:user_with_testimonial)
    @popular = contributed_repositories(:popular_gem)
    @small = contributed_repositories(:small_gem)
    @number = 0
  end

  test "points are the share of merged pull requests times the stars" do
    merge(@popular, 20)
    merge(@small, 1)

    assert_equal [ [ @popular, 20, 100.0 ], [ @small, 1, 2.5 ] ],
      @user.contributions.map { |c| [ c.repository, c.merged_count, c.points ] }
  end

  test "own, non-Ruby, forked, unavailable and starless repositories do not count" do
    [
      { name_with_owner: "#{@user.username.upcase}/own" },
      { language: "Go" },
      { fork: true },
      { available: false },
      { stars: 0 }
    ].each_with_index { |attributes, i| merge(repository("R_#{i}", **attributes), 1) }

    assert_empty @user.contributions
  end

  test "a repository with no counted total gives no points and a share never exceeds the stars" do
    merge(repository("R_empty", merged_prs_count: 0), 1)
    merge(repository("R_over", merged_prs_count: 1), 3)

    assert_equal [ 100.0, 0.0 ], @user.contributions.map(&:points)
  end

  test "recalculate_contributions! stores all-time and last-24-hour totals" do
    merge(@popular, 2, at: 23.hours.ago)
    merge(@popular, 2, at: 25.hours.ago)

    @user.recalculate_contributions!

    assert_equal [ 20, 10, 4, 1 ],
      @user.reload.values_at(:contribution_score, :contribution_score_today, :contributed_prs_count,
        :contributed_repos_count)
  end

  test "stored scores are whole stars" do
    merge(@small, 1)

    @user.recalculate_contributions!

    assert_equal 3, @user.reload.contribution_score
  end

  test "total stars add contribution points to personal stars" do
    @user.update_columns(github_stars_sum: 7, stars_gained: 2, contribution_score: 20, contribution_score_today: 10)

    assert_equal [ 27, 12 ], [ @user.total_stars, @user.total_stars_gained ]
  end

  test "record_contribution_snapshot! keeps one row per day" do
    @user.update_columns(github_stars_sum: 7)
    merge(@popular, 2)
    @user.recalculate_contributions!
    @user.record_contribution_snapshot!
    merge(@popular, 2)
    @user.recalculate_contributions!

    assert_no_difference -> { ContributionSnapshot.count } do
      @user.record_contribution_snapshot!
    end
    snapshot = @user.contribution_snapshots.sole
    assert_equal [ 7, 20, 20, 4, 1 ],
      snapshot.values_at(:stars, :score, :score_today, :merged_prs_count, :repos_count)
  end

  test "hiding after syncs have stopped does not bring an old day's points back" do
    merge(@popular, 2, at: 5.days.ago)
    merge(@small, 1, at: 30.days.ago)
    @user.update_columns(contributions_synced_at: 5.days.ago + 1.hour)
    @user.recalculate_contributions!

    @user.hide_contribution!(@small)

    assert_equal 0, @user.reload.contribution_score_today
  end

  private

  def merge(repository, count, at: 1.hour.ago)
    count.times do
      @user.merged_pull_requests.create!(contributed_repository: repository, number: @number += 1, merged_at: at)
    end
  end

  def repository(github_id, **attributes)
    ContributedRepository.create!({ github_id:, name_with_owner: "org/#{github_id}", language: "Ruby",
      stars: 100, merged_prs_count: 10 }.merge(attributes))
  end
end
