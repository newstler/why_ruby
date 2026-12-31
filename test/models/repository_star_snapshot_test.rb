require "test_helper"

class RepositoryStarSnapshotTest < ActiveSupport::TestCase
  setup do
    @popular = contributed_repositories(:popular_gem)
  end

  test "records today's stars of every countable repository" do
    RepositoryStarSnapshot.record!

    assert_equal ContributedRepository.countable.count, RepositoryStarSnapshot.where(recorded_on: Date.current).count
    assert_equal 1000, @popular.star_snapshots.sole.stars
  end

  test "a second run on the same day updates the row" do
    RepositoryStarSnapshot.record!
    @popular.update!(stars: 1005)
    RepositoryStarSnapshot.record!

    assert_equal 1005, @popular.star_snapshots.sole.stars
  end

  test "a repository the run could not refresh gets no row for the day" do
    started = Time.current
    @popular.update!(refreshed_at: started + 1.minute)
    contributed_repositories(:small_gem).update!(refreshed_at: 1.day.ago)

    RepositoryStarSnapshot.record!(refreshed_since: started)

    assert_equal [ @popular.id ], RepositoryStarSnapshot.pluck(:contributed_repository_id)
  end

  test "forgets rows older than the charts show" do
    old = @popular.star_snapshots.create!(recorded_on: StarSnapshot::HISTORY_WINDOW.ago.to_date - 1, stars: 1)

    RepositoryStarSnapshot.record!

    assert_not RepositoryStarSnapshot.exists?(old.id)
  end

  test "histories are oldest first, keyed by repository" do
    @popular.star_snapshots.create!(recorded_on: Date.current, stars: 1000)
    @popular.star_snapshots.create!(recorded_on: Date.yesterday, stars: 990)

    histories = RepositoryStarSnapshot.histories([ @popular ])

    assert_equal [ [ Date.yesterday, 990 ], [ Date.current, 1000 ] ], histories.fetch(@popular.id)
  end

  test "the nightly update records, a single user's first one does not" do
    User.update_contributions!(users(:user_with_testimonial).id, api_token: nil)
    assert_equal 0, RepositoryStarSnapshot.count

    ContributedRepository.update_all(refreshed_at: 1.hour.from_now)
    User.update_contributions!(api_token: nil)
    assert_operator RepositoryStarSnapshot.count, :>, 0
  end
end
