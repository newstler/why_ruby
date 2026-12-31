require "test_helper"

class MagazineControllerTest < ActionDispatch::IntegrationTest
  setup do
    travel_to Time.zone.local(2026, 12, 31, 12)
    @issue = Issue.build_recap!(author: users(:admin_user))
    @post = @issue.post
  end

  test "an unpublished issue is hidden, but opens with its preview token" do
    get magazine_path(@post)
    assert_response :not_found

    get magazine_path(@post, preview: @issue.preview_token)
    assert_response :success
  end

  test "a published issue shows the letter, numbers, rankings and asks" do
    @post.update!(published: true)

    get magazine_path(@post)

    assert_response :success
    assert_select "h1", text: /RubyCommunity.org 2026 Recap/
    assert_select "[data-ranking]", minimum: 2
    assert_select "#comments"
    assert_match "Happy New Year 2027", response.body
  end

  test "an ordinary post in the Magazine category still opens" do
    post = users(:admin_user).posts.create!(title: "Not an issue", content: "Words", category: @post.category, published: true)

    get post_path(post.category, post)

    assert_response :success
  end

  test "a post address outside /magazine redirects there" do
    @post.update!(published: true, category: categories(:general))

    get post_path(@post.category, @post)

    assert_redirected_to magazine_url(@post)
  end
end
