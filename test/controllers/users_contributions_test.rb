require "test_helper"

class UsersContributionsTest < ActionDispatch::IntegrationTest
  setup do
    User.update_all(public: false)
    # name => [stars, gained today, points, points today]
    @users = {
      "Owner" => [ 500, 0, 0, 0 ],
      "Contributor" => [ 0, 0, 600, 0 ],
      "Rising" => [ 10, 1, 0, 0 ],
      "Shipper" => [ 0, 0, 40, 30 ]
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

  test "a card shows one number of stars, personal and contributed together" do
    User.where(name: "Shipper").update_all(github_stars_sum: 5, stars_gained: 2)

    get users_path

    card = css_select("#users-grid-mobile a").find { _1.text.include?("Shipper") }
    assert_select card, "span.font-semibold", text: "45", count: 1
    assert_select card, "span.font-semibold", text: "40", count: 0
    assert_select card, "[title='Stars gained since yesterday']", text: "+32", count: 1
  end

  test "a card counts merged pull requests in other projects" do
    User.where(name: "Shipper").update_all(contributed_prs_count: 12)
    User.where(name: "Rising").update_all(contributed_prs_count: 1)

    get users_path

    assert_select "#users-grid-mobile", /12\s+Contributions/
    assert_select "#users-grid-mobile", /1\s+Contribution\b/
  end

  test "top contributors are ranked by personal and contributed stars together" do
    get users_path(sort: "top")

    assert_equal %w[Contributor Owner Shipper Rising], ranked_names
  end

  test "top projects counts own and contributed projects together" do
    { "Owner" => [ 5, 0 ], "Contributor" => [ 0, 8 ], "Rising" => [ 3, 3 ], "Shipper" => [ 1, 1 ] }.each do |name, (own, theirs)|
      User.where(name:).update_all(github_repos_count: own, contributed_repos_count: theirs)
    end

    get users_path(sort: "projects")

    assert_equal %w[Contributor Rising Owner Shipper], ranked_names
  end

  test "posts, comments and top stars are no longer offered" do
    get users_path

    labels = css_select("[data-dropdown-target='menu'] a").map { _1.text.strip }
    assert_empty labels & [ "Top posts", "Top comments", "Top stars" ]
    assert_includes labels, "Top projects"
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
    assert_select "#contributions_panel span.text-gray-400", text: "10"
    assert_select "#contributions_panel", { text: /points/, count: 0 }
    assert_select "#contributions_panel svg", minimum: 3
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
