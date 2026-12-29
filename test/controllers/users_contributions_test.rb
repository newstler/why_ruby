require "test_helper"

class UsersContributionsTest < ActionDispatch::IntegrationTest
  setup do
    User.update_all(public: false)
    # name => [stars, gained today, points, points today]
    @users = {
      "Owner" => [ 500, 0, 0.0, 0.0 ],
      "Contributor" => [ 0, 0, 600.0, 0.0 ],
      "Rising" => [ 10, 1, 0.0, 0.0 ],
      "Shipper" => [ 0, 0, 40.0, 30.0 ]
    }
    users(:user_with_testimonial, :user_without_testimonial, :admin_user, :user_no_testimonial)
      .zip(@users).each do |user, (name, (stars, gained, score, today))|
        user.update_columns(public: true, name:, github_stars_sum: stars, stars_gained: gained,
          contribution_score: score, contribution_score_today: today)
      end
  end

  test "the default puts today's points and stars first and breaks ties by the totals" do
    get users_path

    assert_equal %w[Shipper Rising Contributor Owner], ranked_names
  end

  test "users can be sorted by all-time contributions" do
    get users_path(sort: "contributions")

    assert_equal %w[Contributor Shipper Owner Rising], ranked_names
  end

  test "users can be sorted by today's contributions" do
    get users_path(sort: "contributions_today")

    assert_equal %w[Shipper Contributor], ranked_names.first(2)
  end

  test "a profile lists contributed repositories with their points" do
    user = users(:user_with_testimonial)
    repository = contributed_repositories(:popular_gem)
    2.times { |i| user.merged_pull_requests.create!(contributed_repository: repository, number: i, merged_at: 1.day.ago) }
    user.recalculate_contributions!

    get user_path(user)

    assert_select "[data-tabs-name='contributions'][data-tabs-target='tab']", /Contributions\s+1/
    assert_select "#contributions_panel a[href=?]", repository.url
    assert_select "#contributions_panel", /2 of 200 merged PRs/
    assert_select "#contributions_panel", /10 points/
  end

  test "a profile without contributions has no tab" do
    get user_path(users(:user_with_testimonial))

    assert_select "[data-tabs-name='contributions']", false
  end

  private

  # The mobile grid is the single column, so its order is the ranking.

  def ranked_names
    css_select("#users-grid-mobile h2").map { _1.text.strip }
  end
end
