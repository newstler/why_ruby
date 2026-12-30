require "test_helper"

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
end
