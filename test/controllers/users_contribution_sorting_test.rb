require "test_helper"

class UsersContributionSortingTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:user_with_testimonial)
    # name => [repository stars, all merged PRs, the user's PRs, days since the latest one]
    # Points: org/alpha 10, org/bravo 500, org/charlie 90
    { "alpha" => [ 1000, 100, 1, 1 ], "bravo" => [ 500, 2, 2, 30 ], "charlie" => [ 90, 3, 3, 10 ] }
      .each_with_index do |(name, (stars, total, mine, days)), r|
        repository = ContributedRepository.create!(github_id: "R_#{name}", name_with_owner: "org/#{name}",
          language: "Ruby", stars:, merged_prs_count: total)
        mine.times do |i|
          @user.merged_pull_requests.create!(contributed_repository: repository, number: r * 10 + i,
            merged_at: (days + i).days.ago + 1.hour)
        end
      end
    @user.recalculate_contributions!
  end

  {
    nil => %w[alpha bravo charlie], # org/alpha is the only one that gained today
    { contribution_sort: "stars" } => %w[bravo charlie alpha],
    { contribution_sort: "stars", contribution_dir: "asc" } => %w[alpha charlie bravo],
    { contribution_sort: "recent" } => %w[alpha charlie bravo],
    { contribution_sort: "prs" } => %w[charlie bravo alpha],
    { contribution_sort: "repo_stars" } => %w[alpha bravo charlie],
    { contribution_sort: "az", contribution_dir: "asc" } => %w[alpha bravo charlie],
    { contribution_sort: "az", contribution_dir: "desc" } => %w[charlie bravo alpha]
  }.each do |params, expected|
    test "contributions sorted by #{params || 'default'}" do
      get user_path(@user, params)

      assert_equal expected, contribution_names
    end
  end

  test "with nothing gained today, contributions keep their usual order and offer no trending sort" do
    @user.update_columns(contribution_score_today: 0)

    get user_path(@user, contribution_sort: "trending")

    assert_equal %w[bravo charlie alpha], contribution_names
    assert_equal "Smallest Contributions", menu_labels("contributions").first
    assert_empty menu_labels("contributions").grep(/Trending/i)
  end

  test "projects that gained today come first, and trending leads the menu" do
    add_project "quiet", stars: 50
    add_project "rising", stars: 5, gained: 3

    get user_path(@user)

    assert_equal %w[rising quiet], project_names
    assert_equal "Least Trending", menu_labels("projects").first
    assert_select "[data-tabs-name='projects'] button span", "Trending today"
  end

  test "with nothing gained today, projects offer no trending sort" do
    add_project "quiet", stars: 50
    add_project "still", stars: 5

    get user_path(@user, project_sort: "trending")

    assert_equal "Least Recent", menu_labels("projects").first
    assert_empty menu_labels("projects").grep(/Trending/i)
  end

  test "the list stays in trending order after a repository is hidden" do
    add_project "quiet", stars: 50
    add_project "rising", stars: 5, gained: 3
    add_project "gone", stars: 1
    sign_in @user

    post user_settings_repository_hide_path, params: { repo_url: "https://github.com/x/gone" }, as: :turbo_stream

    assert_operator response.body.index("x/rising"), :<, response.body.index("x/quiet")
  end

  test "a tile shows the share gained today on the grey star" do
    get user_path(@user)

    # Only org/alpha has a pull request merged within the last day, worth 10 stars
    assert_select "#contributions_panel [data-single-column] [title='Stars gained since yesterday']", text: "+10", count: 1
  end

  test "tiles show no gain once nothing was gained at the last scoring" do
    @user.update_columns(contribution_score_today: 0)

    get user_path(@user)

    assert_select "#contributions_panel [data-single-column] [title='Stars gained since yesterday']", false
  end

  test "sorting contributions keeps the Contributions tab open" do
    get user_path(@user, contribution_sort: "prs")

    assert_select "[data-controller='tabs'][data-tabs-active-value='contributions']"
  end

  test "the menu offers the opposite direction for the current sort" do
    get user_path(@user, contribution_sort: "az", contribution_dir: "asc")

    assert_select "[data-tabs-name='contributions'] a[href*='contribution_dir=desc']", "Z-A"
  end

  test "the sorts are named after what they order" do
    get user_path(@user)

    labels = css_select("[data-tabs-name='contributions'] [data-dropdown-target='menu'] a").map { _1.text.strip }
    assert_equal [ "Least Trending", "Top Contributions", "Recently Active", "Most PRs", "Top Projects", "A-Z" ], labels
  end

  test "the community awards list most trending right after trending today" do
    get users_path

    assert_equal %w[trending most_trending], css_select("[data-award]").first(2).map { _1["data-award"] }
  end

  test "most trending puts whoever led the most days first" do
    other = users(:user_without_testimonial)
    @user.update_columns(trending_days_count: 2)
    other.update_columns(trending_days_count: 5)

    get users_path(sort: "most_trending")

    profiles = css_select("#users-grid-mobile h2").map { _1.text.strip }
    assert_equal [ other, @user ].map(&:display_name), profiles.first(2)
    assert_select "[data-award=most_trending][aria-current=true]"
  end

  test "hiding a contribution keeps the chosen order, and so does the next button" do
    sign_in @user
    alpha = ContributedRepository.find_by!(github_id: "R_alpha")

    post user_settings_contribution_hide_path,
      params: { repository_id: alpha.id, contribution_sort: "az", contribution_dir: "desc" }, as: :turbo_stream

    assert_operator response.body.index("charlie</span>"), :<, response.body.index("bravo</span>")
    assert_includes response.body, %(name="contribution_sort" value="az")
    assert_includes response.body, %(name="contribution_dir" value="desc")
  end

  test "hiding a contribution redraws the star total on narrow screens too" do
    sign_in @user
    alpha = ContributedRepository.find_by!(github_id: "R_alpha")

    get user_path(@user)
    assert_select ".profile-stars-mobile", 1

    post user_settings_contribution_hide_path, params: { repository_id: alpha.id }, as: :turbo_stream

    assert_includes response.body, %(targets=".profile-stars-mobile")
  end

  test "hiding a repository keeps the chosen order, and so does the next button" do
    add_project "apple", stars: 1
    add_project "mango", stars: 50
    add_project "zebra", stars: 10
    sign_in @user

    post user_settings_repository_hide_path,
      params: { repo_url: "https://github.com/x/mango", project_sort: "az", project_dir: "desc" }, as: :turbo_stream

    assert_operator response.body.index("x/zebra"), :<, response.body.index("x/apple")
    assert_includes response.body, %(name="project_sort" value="az")
    assert_includes response.body, %(name="project_dir" value="desc")
  end

  test "hiding a repository redraws the star total on narrow screens too" do
    add_project "gone", stars: 40
    sign_in @user

    post user_settings_repository_hide_path, params: { repo_url: "https://github.com/x/gone" }, as: :turbo_stream

    assert_includes response.body, %(targets=".profile-stars-mobile")
  end

  private

  def add_project(name, stars:, gained: 0)
    @user.projects.where.not("github_url LIKE ?", "https://github.com/x/%").destroy_all
    project = @user.projects.create!(name:, github_url: "https://github.com/x/#{name}", stars:, pushed_at: 1.day.ago)
    return if gained.zero?

    project.star_snapshots.create!(stars: stars - gained, recorded_on: Date.yesterday)
    project.star_snapshots.create!(stars:, recorded_on: Date.current)
  end

  def project_names = css_select("#projects_panel [data-single-column] h3").map { _1.text.strip.delete_prefix("x/") }

  def contribution_names = css_select("#contributions_panel [data-single-column] h3").map { _1.text.strip.delete_prefix("org/") }

  def menu_labels(tab) = css_select("[data-tabs-name='#{tab}'] [data-dropdown-target='menu'] a").map { _1.text.strip }
end
