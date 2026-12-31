require "test_helper"

class UsersUserCardTest < ActionDispatch::IntegrationTest
  setup do
    User.update_all(public: false)
    @user = users(:user_with_testimonial)
    @user.update_columns(public: true, github_stars_sum: 300, contribution_score: 100,
      github_repos_count: 12, contributed_repos_count: 1, published_posts_count: 2, published_comments_count: 0)
  end

  test "own and contributed stars earned each day share one plot" do
    project = @user.projects.create!(name: "p", github_url: "https://github.com/x/p", stars: 300)
    project.star_snapshots.create!(recorded_on: 1.day.ago.to_date, stars: 290)
    project.star_snapshots.create!(recorded_on: Date.current, stars: 300)

    get users_path

    assert_select "#users-grid-mobile footer [data-controller='trend'] svg" do
      # Drawn last, so the own line lies over the contributed one
      assert_select "polyline", 2
      assert_select "polyline:last-of-type.text-amber-400"
    end
    # What the tooltip fills in: a star before each number, and no plus signs
    assert_select "#users-grid-mobile footer [data-trend-target='tooltip']", text: /\A\s*own\s+contributed\s*\z/ do
      assert_select "[data-trend-target='own'] svg.text-amber-400"
      assert_select "[data-trend-target='contributed'] svg.text-gray-400"
    end
  end

  test "one line sets own and contributed projects either side of a bar split by those counts" do
    get users_path

    assert_select "#users-grid-mobile footer [data-side='own']", text: /\A\s*12 projects\s+12\s*\z/
    assert_select "#users-grid-mobile footer [data-side='contributed']", text: /\A\s*1 contributed project\s+1\s*\z/
    # Icons stand for the words, which are read out
    assert_select "#users-grid-mobile footer [data-side] svg", 2
    assert_select "#users-grid-mobile footer [data-share='own'][style=?]", "width: 92.3%"
    assert_select "#users-grid-mobile footer [data-share='contributed'][style=?]", "width: 7.7%"
    assert_select "#users-grid-mobile footer [role=tooltip]", false
  end

  test "the bar follows the counts, so projects without stars still show on it" do
    @user.update_columns(github_stars_sum: 0, github_repos_count: 2, contributed_repos_count: 165)

    get users_path

    assert_select "#users-grid-mobile footer [data-share='own'].min-w-1[style=?]", "width: 1.2%"
  end

  test "large counts are written with separators" do
    @user.update_columns(contributed_repos_count: 4073)

    get users_path

    assert_select "#users-grid-mobile footer [data-side='contributed']", text: /4,073 contributed projects/
  end

  test "there is no plot when nothing was earned lately" do
    @user.projects.destroy_all # the fixtures give them history

    get users_path

    assert_select "#users-grid-mobile footer [data-side='own']"
    assert_select "#users-grid-mobile footer polyline", false
  end

  test "somebody with nothing to count has no metadata strip" do
    @user.update_columns(github_stars_sum: 0, contribution_score: 0, github_repos_count: 0,
      contributed_repos_count: 0, published_posts_count: 0)

    get users_path

    assert_select "#users-grid-mobile h2"
    assert_select "#users-grid-mobile footer", false
  end

  test "the home page's testimonial cards stay as they were" do
    get root_path

    assert_select "[data-side], [data-share]", false
  end
end
