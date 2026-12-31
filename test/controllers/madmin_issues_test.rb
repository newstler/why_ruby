require "test_helper"

class MadminIssuesTest < ActionDispatch::IntegrationTest
  setup do
    travel_to Time.zone.local(2026, 12, 31, 12)
    @admin = admins(:one)
    get admins_verify_magic_link_path(token: @admin.generate_magic_link_token)
  end

  test "creates the recap, edits it, previews the email and publishes" do
    post "/madmin/issues"
    issue = Issue.last
    assert_redirected_to "/madmin/issues/#{issue.id}"

    patch "/madmin/issues/#{issue.id}", params: { issue: { sections: { letter: "My letter" } } }
    assert_equal "My letter", issue.reload.sections["letter"]
    assert_equal "My letter", issue.post.content

    get "/madmin/issues/#{issue.id}"
    assert_response :success

    get "/madmin/issues/#{issue.id}/email_preview"
    assert_match "See your stats", response.body

    post "/madmin/issues/#{issue.id}/publish"
    assert issue.post.reload.published?
  end

  test "test send goes to the signed-in admin only" do
    issue = Issue.build_recap!(author: users(:admin_user))

    assert_emails 1 do
      post "/madmin/issues/#{issue.id}/test_email"
    end
    assert_equal [ @admin.email ], ActionMailer::Base.deliveries.last.to
  end

  test "send enqueues the job only for a published article" do
    issue = Issue.build_recap!(author: users(:admin_user))
    assert_no_enqueued_jobs(only: SendIssueJob) { post "/madmin/issues/#{issue.id}/deliver" }

    issue.post.update!(published: true)
    Setting.instance.update!(resend_api_key: "re_test")
    assert_enqueued_with(job: SendIssueJob) { post "/madmin/issues/#{issue.id}/deliver" }
  end
end
