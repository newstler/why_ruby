require "test_helper"

class IssueTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    travel_to Time.zone.local(2026, 12, 31, 12)
    @author = users(:admin_user)
    @member = users(:user_with_testimonial)
    @member.update_columns(github_stars_sum: 150)
    @issue = Issue.build_recap!(author: @author)
  end

  test "builds an unpublished article in Magazine with figures and default copy" do
    assert_equal "RubyCommunity.org 2026 Recap", @issue.post.title
    assert_equal "Magazine", @issue.post.category.name
    assert_not @issue.post.published?
    assert_equal User.visible.count, @issue.figures["members"]
    assert_match "Happy New Year", @issue.sections["subject"]
  end

  test "building twice returns the same issue" do
    assert_equal @issue, Issue.build_recap!(author: @author)
  end

  test "ranking rows drop members who went private or were removed" do
    assert_includes @issue.people_rows("creators").map(&:user), @member

    @member.update!(public: false)
    assert_not_includes @issue.people_rows("creators").map(&:user), @member

    @member.update!(public: true)
    @issue.exclude!("user:#{@member.id}")
    assert_not_includes @issue.people_rows("creators").map(&:user), @member
  end

  test "project rows drop projects hidden after the figures were computed" do
    project = projects(:rails_project)
    assert_includes @issue.project_rows("stars").map(&:key), project.github_url.downcase

    project.update!(hidden: true)
    assert_not_includes @issue.project_rows("stars").map(&:key), project.github_url.downcase
  end

  test "editing the article never asks for an AI summary" do
    assert_no_enqueued_jobs only: GenerateSummaryJob do
      @issue.post.update!(title: "Another title", content: "Another letter")
    end
  end

  test "recomputing refreshes the numbers and keeps edited prose" do
    @issue.update_prose!("next_steps" => "My own words")
    users(:user_without_testimonial).update!(public: false)

    @issue.recompute!

    assert_equal User.visible.count, @issue.figures["members"]
    assert_match "of the #{User.visible.count} of us", @issue.sections["letter"]
    assert_equal "My own words", @issue.sections["next_steps"]
  end

  test "drafting keeps prose that is already there" do
    @issue.update!(sections: @issue.sections.merge("letter" => "My own words"))
    @issue.draft_prose!
    assert_equal "My own words", @issue.sections["letter"]
  end
end
