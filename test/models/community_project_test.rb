require "test_helper"

class CommunityProjectTest < ActiveSupport::TestCase
  setup do
    @fan = users(:user_with_testimonial)
    @other = users(:user_without_testimonial)
    @popular = contributed_repositories(:popular_gem)
  end

  def names(**options) = CommunityProject.page(**options).map(&:name)

  def merge!(user, repository, number: 1, at: 2.days.ago)
    MergedPullRequest.create!(user:, contributed_repository: repository, number:, merged_at: at)
  end

  test "lists visible personal projects and counted contributions" do
    merge!(@fan, @popular)

    assert_equal %w[admin-tool awesome-rails-gem popular-gem], names
  end

  test "lists a repository once, whatever the case of its address" do
    both = ContributedRepository.create!(github_id: "R_both", name_with_owner: "Admin_Test/Admin-Tool",
      language: "Ruby", stars: 500, merged_prs_count: 2)
    merge!(@fan, both)

    project = CommunityProject.page.find { |p| p.name == "admin-tool" }

    assert_equal 1, CommunityProject.page.count { |p| p.name.casecmp?("admin-tool") }
    assert_equal project.url.split("/")[-2], project.owner
    assert_equal [ users(:admin_user), @fan ].map(&:id).sort, project.members.map(&:id).sort
  end

  test "leaves out what its owner hid, even when others contributed" do
    hidden = ContributedRepository.create!(github_id: "R_hidden", name_with_owner: "rubyist1/secret-project",
      language: "Ruby", stars: 10, merged_prs_count: 1)
    merge!(@other, hidden)

    assert_not_includes names, "secret-project"
  end

  test "leaves out hidden contributions and private people" do
    merge!(@fan, @popular)
    merge!(@other, contributed_repositories(:small_gem))
    HiddenContribution.create!(user: @fan, contributed_repository: @popular)
    @other.update_columns(public: false)
    users(:admin_user).update_columns(public: false)

    assert_equal %w[awesome-rails-gem], names
  end

  test "ignores a contribution to a repository under one's own login" do
    own = ContributedRepository.create!(github_id: "R_own", name_with_owner: "rubyist1/mine",
      language: "Ruby", stars: 3, merged_prs_count: 1)
    merge!(@fan, own)

    assert_not_includes names, "mine"
  end

  test "lists only what the given people own or contribute to" do
    merge!(@other, @popular)

    assert_equal %w[popular-gem], names(people: User.where(id: @other.id))
    assert_equal %w[admin-tool awesome-rails-gem], names(except: [ @popular.url.downcase ])
  end

  test "names the owner of a repository nobody here owns" do
    merge!(@fan, @popular)
    project = CommunityProject.page(sort: "stars").first

    assert_equal "bigorg", project.owner
    assert_equal "https://github.com/bigorg/popular-gem", project.url
    assert_equal 1000, project.stars
  end

  test "sorts by stars, recency and today's gain" do
    merge!(@fan, @popular, at: 1.minute.ago)

    assert_equal %w[popular-gem admin-tool awesome-rails-gem], names(sort: "recent")
    assert_equal %w[admin-tool awesome-rails-gem popular-gem], names(sort: "trending")
  end

  test "trending counts what contributed repositories gained" do
    merge!(@fan, @popular)
    @popular.star_snapshots.create!(recorded_on: Date.yesterday, stars: 900)
    @popular.star_snapshots.create!(recorded_on: Date.current, stars: 1000)

    project = CommunityProject.page(sort: "trending").first

    assert_equal "popular-gem", project.name
    assert_equal 100, project.gained
  end

  test "a project without star history gained nothing" do
    merge!(@fan, @popular)

    gains = CommunityProject.page.to_h { |project| [ project.name, project.gained ] }

    assert_equal 0, gains.fetch("popular-gem")
    assert_equal 20, gains.fetch("admin-tool")
  end

  test "pages the list and survives an odd page or sort" do
    assert_equal 1, CommunityProject.page(per: 1, page: 2).size
    assert_equal 2, CommunityProject.page(per: 1).total_count
    assert_equal names, names(page: "junk", sort: "junk")
  end

  test "knows who has a listed project" do
    merge!(@other, @popular)

    assert_equal [ @fan, @other, users(:admin_user) ].map(&:id).to_set, CommunityProject.member_ids
  end

  test "shows the stars it is sorted by when the two sources differ" do
    both = ContributedRepository.create!(github_id: "R_both", name_with_owner: "admin_test/admin-tool",
      language: "Ruby", stars: 600, merged_prs_count: 2)
    merge!(@fan, both)

    assert_equal 600, CommunityProject.page.find { |p| p.name == "admin-tool" }.stars
  end

  test "one record of stars is no gain" do
    merge!(@fan, @popular)
    @popular.star_snapshots.create!(recorded_on: Date.current, stars: 1000)

    assert_equal 0, CommunityProject.page(sort: "trending").find { |p| p.name == "popular-gem" }.gained
  end

  test "does not show private people or hidden contributions on a card" do
    merge!(@fan, @popular)
    merge!(@other, @popular, number: 2)
    merge!(users(:admin_user), @popular, number: 3)
    @other.update_columns(public: false)
    HiddenContribution.create!(user: users(:admin_user), contributed_repository: @popular)

    assert_equal [ @fan ], CommunityProject.page.find { |p| p.name == "popular-gem" }.members
  end

  test "orders people by their merged pull requests, not by their stars" do
    users(:admin_user).update_columns(github_stars_sum: 9000)
    merge!(users(:admin_user), @popular, number: 1)
    merge!(@other, @popular, number: 2)
    merge!(@other, @popular, number: 3)

    assert_equal [ @other, users(:admin_user) ], CommunityProject.page.find { |p| p.name == "popular-gem" }.members
  end

  test "puts the owner of a member's project before its contributors" do
    @fan.update_columns(github_stars_sum: 9000)
    both = ContributedRepository.create!(github_id: "R_both", name_with_owner: "admin_test/admin-tool",
      language: "Ruby", stars: 500, merged_prs_count: 3)
    merge!(@fan, both, number: 1)
    merge!(@fan, both, number: 2)

    assert_equal [ users(:admin_user), @fan ], CommunityProject.page.find { |p| p.name == "admin-tool" }.members
  end

  test "sorts by how many people here are on a project, then by stars" do
    merge!(@fan, @popular)
    merge!(@other, @popular, number: 2)

    assert_equal %w[popular-gem admin-tool awesome-rails-gem], names(sort: "contributors")
  end

  test "counts everyone on a project, also when only some are asked for" do
    merge!(@fan, @popular)
    merge!(@other, @popular, number: 2)

    assert_equal %w[popular-gem awesome-rails-gem], names(sort: "contributors", people: User.where(id: @fan.id))
  end

  def snapshots!(record, *pairs)
    pairs.each { |days_ago, stars| record.star_snapshots.create!(recorded_on: Date.current - days_ago, stars:) }
  end

  def trending = CommunityProject.page(sort: "trending").map { |p| [ p.name, p.gained ] }

  test "a project that lost a star sorts as one that gained nothing" do
    StarSnapshot.delete_all
    snapshots!(projects(:admin_project), [ 1, 10 ], [ 0, 9 ])
    snapshots!(projects(:rails_project), [ 1, 5 ], [ 0, 5 ])

    by_stars = CommunityProject.page(sort: "stars").map(&:name)

    assert_equal by_stars.map { [ _1, 0 ] }, trending
  end

  test "a gain recorded before yesterday is neither shown nor sorted by" do
    StarSnapshot.delete_all
    snapshots!(projects(:rails_project), [ 11, 100 ], [ 10, 150 ])
    snapshots!(projects(:admin_project), [ 1, 5 ], [ 0, 6 ])

    assert_equal [ [ "admin-tool", 1 ], [ "awesome-rails-gem", 0 ] ], trending
  end

  test "a gain over records a few days apart is sorted by as it is shown" do
    StarSnapshot.delete_all
    snapshots!(projects(:rails_project), [ 8, 100 ], [ 1, 150 ])
    snapshots!(projects(:admin_project), [ 1, 5 ], [ 0, 6 ])

    assert_equal [ [ "awesome-rails-gem", 50 ], [ "admin-tool", 1 ] ], trending
  end

  test "a member's project is not sorted by its repository history" do
    StarSnapshot.delete_all
    both = ContributedRepository.create!(github_id: "R_both", name_with_owner: "rubyist1/awesome-rails-gem",
      language: "Ruby", stars: 1000, merged_prs_count: 1)
    merge!(@other, both)
    snapshots!(both, [ 1, 100 ], [ 0, 1000 ])
    snapshots!(projects(:rails_project), [ 0, 1000 ])
    snapshots!(projects(:admin_project), [ 1, 5 ], [ 0, 25 ])

    assert_equal [ [ "admin-tool", 20 ], [ "awesome-rails-gem", 0 ] ], trending
  end

  test "a filter chooses which projects are listed, not what they are sorted by" do
    StarSnapshot.delete_all
    @popular.star_snapshots.delete_all
    theirs = users(:admin_user)
    theirs.projects.create!(github_url: @popular.url, name: "popular-gem", stars: 1000, pushed_at: 1.hour.ago)
    merge!(@other, @popular, at: 30.days.ago)
    merge!(@other, contributed_repositories(:small_gem), at: 2.days.ago)
    snapshots!(theirs.projects.find_by!(name: "popular-gem"), [ 1, 990 ], [ 0, 1000 ])
    people = User.where(id: @other.id)

    assert_equal [ [ "popular-gem", 10 ], [ "small-gem", 0 ] ], CommunityProject.page(people:, sort: "trending").map { [ _1.name, _1.gained ] }
    assert_equal %w[popular-gem small-gem], names(people:, sort: "recent")
  end

  test "the trending sort reads only recent snapshots, not the whole history" do
    sql = CommunityProject.send(:gains_sql, StarSnapshot, :project_id)

    plan = ApplicationRecord.connection.select_all("EXPLAIN QUERY PLAN #{sql}").map { _1["detail"] }.join("\n")

    assert_match "index_star_snapshots_on_recorded_on", plan
  end

end
