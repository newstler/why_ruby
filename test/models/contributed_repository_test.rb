require "test_helper"

class ContributedRepositoryTest < ActiveSupport::TestCase
  test "due_for_refresh takes Ruby, new and week-old repositories" do
    ContributedRepository.update_all(refreshed_at: 1.day.ago)
    ruby = contributed_repositories(:popular_gem)
    other = contributed_repositories(:small_gem)
    other.update!(language: "Go")

    assert_equal [ ruby ], ContributedRepository.due_for_refresh.to_a

    other.update!(refreshed_at: 7.days.ago)
    assert_includes ContributedRepository.due_for_refresh, other

    other.update!(refreshed_at: nil)
    assert_includes ContributedRepository.due_for_refresh, other
  end
end
