require "test_helper"

class CommunityProjectTrendingTest < ActiveSupport::TestCase
  setup do
    StarSnapshot.delete_all
    @winner, @runner_up = projects(:rails_project), projects(:admin_project)
  end

  def record(project, days_ago, stars)
    project.star_snapshots.create!(recorded_on: days_ago.days.ago.to_date, stars:)
  end

  test "counts the days each project gained more stars than any other" do
    [ [ 3, 10, 10 ], [ 2, 15, 12 ], [ 1, 16, 19 ], [ 0, 30, 20 ] ].each do |days_ago, first, second|
      record(@winner, days_ago, first)
      record(@runner_up, days_ago, second)
    end

    CommunityProject.count_trending_days!

    assert_equal 2, @winner.reload.trending_days_count
    assert_equal 1, @runner_up.reload.trending_days_count
    assert_equal @winner.name, CommunityProject.page(sort: "most_trending").first.name
    assert_equal 2, CommunityProject.leaders.fetch("most_trending").ranking_value("most_trending")
  end

  test "gains across a gap of more than a week belong to no day" do
    record(@winner, 30, 10)
    record(@winner, 0, 500)

    CommunityProject.count_trending_days!

    assert_equal 0, @winner.reload.trending_days_count
  end
end
