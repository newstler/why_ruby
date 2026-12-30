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
    nil => %w[bravo charlie alpha],
    { contribution_sort: "stars", contribution_dir: "asc" } => %w[alpha charlie bravo],
    { contribution_sort: "recent" } => %w[alpha charlie bravo],
    { contribution_sort: "prs" } => %w[charlie bravo alpha],
    { contribution_sort: "repo_stars" } => %w[alpha bravo charlie],
    { contribution_sort: "az", contribution_dir: "asc" } => %w[alpha bravo charlie],
    { contribution_sort: "az", contribution_dir: "desc" } => %w[charlie bravo alpha]
  }.each do |params, expected|
    test "contributions sorted by #{params || 'default'}" do
      get user_path(@user, params)

      assert_equal expected, css_select("#contributions_panel [data-single-column] h3").map { _1.text.strip.delete_prefix("org/") }
    end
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
    assert_equal [ "Smallest Contributions", "Recently Active", "Most PRs", "Top Projects", "A-Z" ], labels
  end

  test "the community menu lists most trending right after trending today" do
    get users_path

    labels = css_select("[data-dropdown-target='menu'] a").map { _1.text.strip }
    assert_equal [ "Least trending today", "Most trending", "Top creators", "Most projects", "Top contributors" ], labels.first(5)
  end

  test "most trending puts whoever led the most days first" do
    other = users(:user_without_testimonial)
    @user.update_columns(trending_days_count: 2)
    other.update_columns(trending_days_count: 5)

    get users_path(sort: "most_trending")

    profiles = css_select("#users-grid-mobile h2").map { _1.text.strip }
    assert_equal [ other, @user ].map(&:display_name), profiles.first(2)
    assert_select "[data-dropdown-target='menu'] a", "Rarely trending"
  end
end
