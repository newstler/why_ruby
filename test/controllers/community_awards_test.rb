require "test_helper"

# The award rows above the community lists, which are also how they are sorted.
class CommunityAwardsTest < ActionDispatch::IntegrationTest
  setup do
    User.update_all(public: false)
    @owner, @contributor, @shipper = users(:user_with_testimonial, :user_without_testimonial, :admin_user)
    @owner.update_columns(public: true, name: "Owner", github_stars_sum: 500, github_repos_count: 100,
      trending_days_count: 3, created_at: 3.days.ago)
    @contributor.update_columns(public: true, name: "Contributor", contribution_score: 600,
      contributed_prs_count: 4, company: "Acme", created_at: 2.days.ago)
    @shipper.update_columns(public: true, name: "Shipper", contribution_score: 40, contribution_score_today: 30,
      contributed_prs_count: 9, open_to_work: true, created_at: 1.day.ago)
  end

  def row(key) = css_select("[data-award='#{key}']").first

  def assert_leader(key, user, value)
    assert_select row(key), "a[data-turbo-frame=_top][href=?]", user_path(user), text: /#{user.name}/
    assert_select row(key), "[data-value]", text: value
  end

  test "each row names its leader and the number they lead by" do
    get users_path

    assert_leader "trending", @shipper, /\+30/
    assert_leader "most_trending", @owner, /3 days/
    assert_leader "creators", @owner, /500/
    assert_leader "projects", @owner, /100/
    assert_leader "top", @contributor, /600/
    assert_leader "contributions", @shipper, /9 PRs/
    assert_leader "contributions_today", @shipper, /\+30/
    assert_leader "new", @shipper, /#{I18n.l(@shipper.created_at.to_date, format: "%B %d")}/
    assert_select "[data-award]", 8
    assert_select "[data-controller=dropdown] [data-dropdown-target=menu] a[href*='sort=']", 0
  end

  test "rows and meta tags are all translated" do
    get users_path

    assert_select "[data-award=creators] a", "Top creator"
    assert_no_match(/translation[ _]missing/i, response.body)
    assert_select "meta[name=description][content=?]", I18n.t("meta.users.index.summary")

    get community_projects_path

    assert_select "[data-award=recent] a", "Recently active"
    assert_no_match(/translation[ _]missing/i, response.body)
  end

  test "a row title sorts the list and marks that row" do
    get users_path

    assert_select "[data-award=trending][aria-current=true]"
    assert_select "[data-award=top] a[href=?]", users_path(sort: "top")

    get users_path(sort: "contributions")

    assert_select "[aria-current=true]", 1
    assert_select "[data-award=contributions][aria-current=true]"
    assert_equal %w[Shipper Contributor Owner], css_select("#users-grid-mobile h2").map { _1.text.strip }
  end

  test "an unknown or retired sort falls back to trending today" do
    get users_path(sort: "az", dir: "asc")

    assert_select "[data-award=trending][aria-current=true]"
    assert_equal "Shipper", css_select("#users-grid-mobile h2").first.text.strip
  end

  test "leaders come from the filtered people, and a row nobody leads is empty" do
    get users_path(company: "Acme")

    assert_leader "top", @contributor, /600/
    assert_select row("trending"), "a[data-turbo-frame=_top]", 0
    assert_select "[data-award=top] a[href=?]", users_path(company: "Acme", sort: "top")
  end

  test "open to work follows the text under the headline, in the same line" do
    get users_path

    assert_select "p[data-subtitle] a.inline-flex", text: /Open to work/
  end

  test "a signed-in person's avatar is in the page header" do
    sign_in @owner

    get users_path

    assert_select "nav a[href=?]", user_path(@owner)
  end

  test "the headline says who the developers are" do
    get users_path

    assert_select "p[data-subtitle]", /from around the world\s+who are passionate about Ruby\./
  end

  test "a signed-out person can join from the page header" do
    get users_path

    assert_select "nav form button", "Join"
  end

  test "projects have their own rows, leading to the project" do
    get community_projects_path

    assert_equal %w[trending most_trending stars contributors recent], css_select("[data-award]").map { _1["data-award"] }
    assert_select "[data-award=trending][aria-current=true]"
    assert_select "[data-award=stars] a[href^='https://github.com/']", %r{\w+/\s*\S+}
    assert_select "[data-award=recent] a[href=?]", community_projects_path(sort: "recent")
  end
end
