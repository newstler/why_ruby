require "test_helper"

# A person's place in each of the community rankings, on their profile.
class UsersStandingsTest < ActionDispatch::IntegrationTest
  setup do
    User.update_all(public: false)
    @user, @ahead, @tied = users(:user_with_testimonial, :user_without_testimonial, :admin_user)
    @user.update_columns(public: true, trending_days_count: 47, github_stars_sum: 500, contributed_prs_count: 3)
    @ahead.update_columns(public: true, trending_days_count: 2, github_stars_sum: 900, contributed_prs_count: 3)
    @tied.update_columns(public: true, github_stars_sum: 500)
  end

  def standing(ranking) = css_select(".profile-standings [data-standing='#{ranking}']").first&.text&.squish

  test "shows the place in every ranking with something to show for it" do
    get user_path(@user)

    assert_equal "1st Most trending led 47 days", standing("most_trending")
    assert_equal "2nd Top creators 500", standing("creators")
    assert_equal "1st Most contributions 3 PRs", standing("contributions")
    assert_select ".profile-standings", 2 # one for each layout
    assert_select ".profile-standings [data-standing]", 6
    assert_select "[data-standing=creators] a[href=?]", users_path(sort: "creators")
  end

  test "the best places come first, equal ones in the order of the rankings" do
    get user_path(@user)

    rankings = css_select(".profile-standings").first.css("[data-standing]").map { _1["data-standing"] }
    standings = @user.standings

    assert_equal standings.map(&:ranking), rankings
    assert_equal standings.map(&:place).sort, standings.map(&:place)
    assert_equal "creators", standings.last.ranking # the only 2nd place
    assert_equal %w[most_trending contributions], standings.map(&:ranking) & %w[most_trending contributions]
  end

  test "equal numbers share a place" do
    get user_path(@tied)

    assert_equal "2nd Top creators 500", standing("creators")
  end

  test "leading today's gains earns a crown rather than a place" do
    @user.update_columns(stars_gained: 4, contribution_score_today: 2)

    get user_path(@user)

    assert_select ".profile-crown a[href=?]", users_path(sort: "trending"), text: /Trending today/
    assert_select "[data-standing=trending], [data-standing=contributions_today]", 0
  end

  test "only today's leader is crowned" do
    @user.update_columns(stars_gained: 2)
    @ahead.update_columns(stars_gained: 56)

    get user_path(@user)

    assert_select ".profile-crown a", 0
  end

  test "no crown without a gain today" do
    get user_path(@user)

    assert_select ".profile-crown a", 0
  end

  test "a profile that is not public has no standings" do
    @user.update_columns(public: false)
    sign_in @user

    get user_path(@user)

    assert_select "[data-standing]", 0
    assert_select ".profile-crown a", 0
  end

  test "settings sit in the page header, on your own profile only" do
    sign_in @user
    get user_path(@user)

    assert_select "nav [data-controller=dropdown] button", text: /Settings/, count: 1
    assert_select "#profile_settings", 1

    get user_path(@ahead)

    assert_select "#profile_settings", 0
  end
end
