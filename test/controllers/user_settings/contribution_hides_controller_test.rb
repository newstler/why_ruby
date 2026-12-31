require "test_helper"

class UserSettings::ContributionHidesControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:user_with_testimonial)
    @user.update_columns(public: true)
    @popular = contributed_repositories(:popular_gem)
    @small = contributed_repositories(:small_gem)
    merge(@popular, 2) # 10 stars
    merge(@small, 1)   # 2.5 stars
    @user.recalculate_contributions!
  end

  test "hiding a contribution takes it off the score" do
    sign_in @user

    post user_settings_contribution_hide_path, params: { repository_id: @popular.id }, as: :turbo_stream

    assert_response :success
    assert_equal [ 3, 1, 1 ], @user.reload.values_at(:contribution_score, :contributed_prs_count, :contributed_repos_count)
    assert_equal [ @small ], @user.contributions.map(&:repository)
    assert_equal [ @popular ], @user.contributions(hidden: true).map(&:repository)
  end

  test "hiding a contribution redraws the chart along with the total" do
    sign_in @user

    post user_settings_contribution_hide_path, params: { repository_id: @popular.id }, as: :turbo_stream

    assert_select "turbo-stream[action=replace][targets='.profile-trend']"
  end

  test "showing it again restores the score" do
    sign_in @user
    @user.hide_contribution!(@popular)

    delete user_settings_contribution_hide_path, params: { repository_id: @popular.id }, as: :turbo_stream

    assert_response :success
    assert_equal 13, @user.reload.contribution_score
    assert_empty @user.contributions(hidden: true)
  end

  test "a hidden contribution stays hidden after the next scoring" do
    @user.hide_contribution!(@popular)
    @user.recalculate_contributions!

    assert_equal 3, @user.contribution_score
  end

  test "only the owner sees hidden contributions" do
    @user.hide_contribution!(@popular)

    get user_path(@user)
    assert_select "#contributions_panel a[href=?]", @popular.url, false

    sign_in @user
    get user_path(@user)
    assert_select "#contributions_panel a[href=?]", @popular.url
    assert_select "#contributions_panel h3", "Hidden"
  end

  test "the owner keeps the tab after hiding every contribution" do
    @user.hide_contribution!(@popular)
    @user.hide_contribution!(@small)
    sign_in @user

    get user_path(@user)

    assert_select "[data-tabs-name='contributions'][data-tabs-target='tab']"
  end

  test "signing in is required" do
    post user_settings_contribution_hide_path, params: { repository_id: @popular.id }

    assert_response :redirect
    assert_empty @user.hidden_contributions
  end

  test "a repository you have not contributed to cannot be hidden" do
    sign_in users(:user_without_testimonial)

    post user_settings_contribution_hide_path, params: { repository_id: @popular.id }

    assert_response :not_found
  end

  private

  def merge(repository, count)
    count.times { |i| @user.merged_pull_requests.create!(contributed_repository: repository, number: i, merged_at: 2.days.ago) }
  end
end
