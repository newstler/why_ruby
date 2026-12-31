require "test_helper"

class MadminIssueNavigationTest < ActionDispatch::IntegrationTest
  setup do
    travel_to Time.zone.local(2026, 12, 31, 12)
    get admins_verify_magic_link_path(token: admins(:one).generate_magic_link_token)
    @issue = Issue.build_recap!(author: users(:admin_user))
  end

  test "the sidebar leads to the magazine" do
    get "/madmin/issues"

    assert_select "aside a[href=?]", "/madmin/issues"
  end

  test "the post screen of an issue goes to the issue, which holds the whole article" do
    get "/madmin/posts/#{@issue.post.slug}"
    assert_redirected_to "/madmin/issues/#{@issue.id}"

    get "/madmin/posts/#{@issue.post.slug}/edit"
    assert_redirected_to "/madmin/issues/#{@issue.id}"
  end
end
