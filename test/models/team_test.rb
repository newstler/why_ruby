require "test_helper"

class TeamTest < ActiveSupport::TestCase
  test "generates slug from name on create" do
    team = Team.new(name: "My Amazing Team")
    team.valid?
    assert_equal "my-amazing-team", team.slug
  end

  test "generates suffixed slug when base slug is taken" do
    Team.create!(name: "Collision Test")
    team_two = teams(:two)
    team_two.update!(name: "Collision Test Extra")
    assert_equal "collision-test-extra", team_two.slug
  end

  test "regenerates slug when name changes" do
    team = teams(:one)
    original_slug = team.slug
    team.update!(name: "Totally New Name")
    assert_equal "totally-new-name", team.slug
    assert_not_equal original_slug, team.slug
  end

  test "handles slug collision on rename" do
    team_one = teams(:one)
    team_two = teams(:two)
    team_two.update!(name: "#{team_one.name} Plus")
    assert_equal "team-one-plus", team_two.slug
  end

  test "sequential suffix on slug collision" do
    Team.create!(name: "Команда")
    team_two = Team.create!(name: "команда")
    assert_equal "komanda-2", team_two.slug
  end

  test "transliterates Cyrillic names to ASCII slugs" do
    team = Team.new(name: "Команда")
    team.valid?
    assert_equal "komanda", team.slug
  end

  test "transliterates accented Latin names to ASCII slugs" do
    team = Team.new(name: "Équipe Française")
    team.valid?
    assert_equal "equipe-francaise", team.slug
  end

  test "transliterates mixed Cyrillic and Latin names" do
    team = Team.new(name: "Über Команда")
    team.valid?
    assert_equal "uber-komanda", team.slug
  end

  test "generates api_key on create" do
    team = Team.create!(name: "API Key Team")
    assert team.api_key.present?
    assert_equal 64, team.api_key.length
  end

  test "regenerate_api_key! updates api_key" do
    team = teams(:one)
    original_key = team.api_key
    team.regenerate_api_key!
    assert_not_equal original_key, team.api_key
    assert_equal 64, team.api_key.length
  end

  test "asking again for the personal team of someone without a company returns the same one" do
    user = users(:user_with_testimonial)
    user.update_columns(company: nil, name: "Solo")
    team = Team.find_or_create_for_user!(user)

    assert_no_difference -> { Team.count } do
      assert_equal team, Team.find_or_create_for_user!(user)
    end
  end

  test "people who share a name each get a personal team" do
    first, second = users(:user_with_testimonial, :user_without_testimonial)
    [ first, second ].each { _1.update_columns(company: nil, name: "Alex") }

    teams = [ first, second ].map { Team.find_or_create_for_user!(_1) }

    assert_equal [ "Alex's Team", "Alex's Team (#{second.username})" ], teams.map(&:name)
  end

  test "a renamed personal team, or a new display name, makes no second team" do
    user = users(:user_with_testimonial)
    user.update_columns(company: nil, name: "Solo")
    team = Team.find_or_create_for_user!(user)
    team.update!(name: "Renamed")
    user.update_columns(name: "Somebody Else")

    assert_no_difference -> { Team.count } do
      assert_equal team, Team.find_or_create_for_user!(user.reload)
    end
  end

  test "a personal team made before owners were recorded is adopted" do
    user = users(:user_with_testimonial)
    user.update_columns(company: nil, name: "Solo")
    team = Team.create!(name: "Solo's Team")
    team.memberships.create!(user:, role: "owner")

    assert_equal team, Team.find_or_create_for_user!(user)
    assert_equal user, team.reload.personal_owner
  end

  test "deleting a user keeps their personal team without an owner" do
    user = User.create!(github_id: 900_100, username: "gone", name: "Gone")
    team = Team.find_or_create_for_user!(user)

    user.destroy!

    assert_nil team.reload.personal_owner_id
  end
end
