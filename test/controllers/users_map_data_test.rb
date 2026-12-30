require "test_helper"
require "rake"

class UsersMapDataTest < ActionDispatch::IntegrationTest
  test "says who has a listed project" do
    with = users(:user_with_testimonial)
    without = users(:user_without_testimonial)
    [ with, without ].each { |user| user.update_columns(latitude: 52.5, longitude: 13.4) }
    Rails.cache.delete("community_map_data/v2")

    get community_map_data_path

    has_projects = response.parsed_body.to_h { |user| [ user["id"], user["has_projects"] ] }
    assert_equal true, has_projects[with.id]
    assert_equal false, has_projects[without.id]
  end

  # The test environment keeps no cache, so these bring their own.
  def with_cache
    previous = Rails.cache
    Rails.cache = ActiveSupport::Cache::MemoryStore.new
    yield
  ensure
    Rails.cache = previous
  end

  test "hiding the only listed project, or showing it again, refreshes the map at once" do
    user = users(:user_with_testimonial)
    user.update_columns(latitude: 52.5, longitude: 13.4)
    listed = -> { get(community_map_data_path) && response.parsed_body.find { _1["id"] == user.id }["has_projects"] }

    with_cache do
      assert_equal true, listed.call

      user.hide_repository!(projects(:rails_project).github_url)
      assert_equal false, listed.call

      user.unhide_repository!(projects(:rails_project).github_url)
      assert_equal true, listed.call
    end
  end

  test "hiding a contribution refreshes the map at once" do
    user = users(:user_without_testimonial)
    user.update_columns(latitude: 52.5, longitude: 13.4)
    repository = contributed_repositories(:popular_gem)
    user.merged_pull_requests.create!(contributed_repository: repository, number: 1, merged_at: 1.day.ago)

    with_cache do
      get community_map_data_path
      user.hide_contribution!(repository)
      get community_map_data_path

      assert_equal false, response.parsed_body.find { _1["id"] == user.id }["has_projects"]
    end
  end

  test "refreshing locations clears the map" do
    Rails.application.load_tasks unless Rake::Task.task_defined?("locations:refresh")
    User.update_all(location: nil)

    with_cache do
      Rails.cache.write(User::MAP_CACHE_KEY, "stale")

      capture_io { Rake::Task["locations:refresh"].execute }

      assert_nil Rails.cache.read(User::MAP_CACHE_KEY)
    end
  end

end
