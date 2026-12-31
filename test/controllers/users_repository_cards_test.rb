require "test_helper"

class UsersRepositoryCardsTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:user_with_testimonial)
    @user.update_columns(public: true)
    @project = @user.projects.create!(name: "charted", github_url: "https://github.com/x/charted",
      description: "Draws things", stars: 130, forks_count: 2, topics: [ "cli" ])
  end

  test "a project card separates the title, the description and the metadata" do
    get user_path(@user)

    assert_select "#projects_panel article", text: /charted/ do
      assert_select "header h3", "charted"
      assert_select "header", text: /130/
      assert_select "p", "Draws things"
    end
  end

  test "a project card shows the stars gained on each day" do
    snapshot(@project, 3 => 100, 2 => 101, 1 => 101, 0 => 130)

    get user_path(@user)

    assert_select "#projects_panel [data-single-column] article", text: /charted/ do
      assert_select "footer svg[aria-label=?]", "30 stars gained in the last 26 weeks"
      assert_select "rect[data-level]", 2
      assert_select "rect[data-level='1'][data-date=?]", 2.days.ago.to_date.iso8601
      assert_select "rect[data-level='4'][data-date=?]", Date.current.iso8601
      assert_select "[data-controller='heatmap'][data-heatmap-gains-value]" do |(chart)|
        gains = JSON.parse(chart["data-heatmap-gains-value"])
        assert_equal [ 1, 29 ], gains.values
        assert_equal "+{stars} stars on {date}", chart["data-heatmap-other-value"]
      end
    end
  end

  test "a lost star and a flat day are left blank" do
    snapshot(@project, 2 => 130, 1 => 128, 0 => 128)

    get user_path(@user)

    assert_select "#projects_panel [data-single-column] article", text: /charted/ do
      assert_select "footer svg path"
      assert_select "rect[data-level]", false
    end
  end

  test "the days still to come this week are drawn paler" do
    travel_to Date.new(2026, 12, 30) do # a Wednesday
      get user_path(@user)

      assert_select "#projects_panel [data-single-column] article", text: /charted/ do
        assert_select "path.stroke-gray-100[d=?]", "M325 57h10M325 70h10M325 83h10"
      end
    end
  end

  test "a project card has no text under the chart" do
    get user_path(@user)

    assert_select "#projects_panel article footer", text: /Last commit|in 90 days|since/, count: 0
  end

  test "contribution cards stack in columns like the home page" do
    @user.merged_pull_requests.create!(contributed_repository: contributed_repositories(:popular_gem), number: 1, merged_at: 2.days.ago)
    @user.recalculate_contributions!

    get user_path(@user)

    assert_select "#contributions_panel div.lg\\:flex > div.space-y-6", 3
  end

  test "the owner's hide button sits beside the title" do
    sign_in @user

    get user_path(@user)

    assert_select "#projects_panel article header h3 + div form button[title=?]", "Hide repository"
  end

  test "a contribution card shows the share of merged pull requests as a bar" do
    repository = contributed_repositories(:popular_gem)
    50.times { |i| @user.merged_pull_requests.create!(contributed_repository: repository, number: i, merged_at: 2.days.ago) }
    @user.recalculate_contributions!

    get user_path(@user)

    assert_select "#contributions_panel article" do
      assert_select "header h3 span.inline-block", minimum: 2
      assert_select "header h3", "bigorg/popular-gem"
      assert_select "header", text: /1,000/
      assert_select "p", "A popular gem"
      assert_select "footer", text: /50 of 200 merged PRs/
      assert_select "footer [data-share-bar][style=?]", "width: 25.0%"
      assert_select "footer", text: /Earned\s+250/
      assert_select "footer [role=tooltip]", "1,000 stars × 50 of 200 merged PRs = 250"
    end
  end

  test "hiding a repository keeps the star history on the remaining cards" do
    snapshot(@project, 5 => 110, 0 => 130)
    other = @user.projects.create!(name: "other", github_url: "https://github.com/x/other", stars: 1)
    sign_in @user

    post user_settings_repository_hide_path, params: { repo_url: other.github_url }, as: :turbo_stream

    assert_response :success
    assert_match "data-level", response.body
  end

  test "the profile header carries the community card's chart under the stars" do
    snapshot(@project, 1 => 100, 0 => 130)

    get user_path(@user)

    # Once for wide screens and once for phones
    assert_select ".profile-trend [data-controller='trend'] polyline", 4
  end

  test "the owner's settings button sits in the header, not under the chart" do
    sign_in @user

    get user_path(@user)

    assert_select "#profile_stars ~ div .profile-trend"
    assert_select "nav [data-controller='dropdown'] button", text: /Settings/
    assert_select "#profile_stars ~ div ~ [data-controller='dropdown']", 0
  end

  test "hiding a repository redraws the chart along with the total" do
    other = @user.projects.create!(name: "other", github_url: "https://github.com/x/other", stars: 1)
    sign_in @user

    post user_settings_repository_hide_path, params: { repo_url: other.github_url }, as: :turbo_stream

    assert_select "turbo-stream[action=replace][targets='.profile-trend']"
  end

  private

  def snapshot(project, stars_by_days_ago)
    stars_by_days_ago.each do |days, stars|
      project.star_snapshots.create!(recorded_on: days.days.ago.to_date, stars:)
    end
  end
end
