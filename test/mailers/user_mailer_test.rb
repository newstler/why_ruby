require "test_helper"

class UserMailerTest < ActionMailer::TestCase
  setup do
    @user = users(:user_with_testimonial)
    @user.update_columns(unconfirmed_email: "new@example.com")
    @mail = UserMailer.email_confirmation(@user)
    @html = Nokogiri::HTML(@mail.html_part.body.to_s)
  end

  test "carries the brand, with a heart small enough for email" do
    heart = @html.at_css("img")

    assert_match %r{\Ahttps?://[^/]+/email/heart\.png\z}, heart["src"]
    assert_equal "♥", heart["alt"]
    assert_operator File.size(Rails.public_path.join("email/heart.png")), :<, 40.kilobytes
  end

  test "offers the confirmation link as a button, as text and in the plain part" do
    links = @html.css("a[href*='email_confirmation/']")

    assert_equal 2, links.size
    assert_includes @mail.text_part.body.to_s, "email_confirmation/"
    assert_includes @html.text, "new@example.com"
  end

  test "links the username to the profile on our site" do
    assert_select @html, "a[href$=?]", "/#{@user.to_param}", text: "@#{@user.username}"
  end

  test "sends people to the community site in production" do
    env = Rails.env
    Rails.env = "production"
    html = Nokogiri::HTML(UserMailer.email_confirmation(@user).html_part.body.to_s)

    assert_select html, "a[href^=?]", "https://rubycommunity.org/email_confirmation/", count: 2
  ensure
    Rails.env = env
  end

  test "is not a subscription mail, so has no unsubscribe link" do
    assert_no_match(/unsubscribe/i, @mail.html_part.body.to_s)
  end

  test "the shared layout links to unsubscribe when a mailer provides the address" do
    html = ApplicationController.render(
      inline: "<p>News</p>", layout: "mailer", assigns: { unsubscribe_url: "https://example.com/stop" }
    )

    assert_select Nokogiri::HTML(html), "a[href=?]", "https://example.com/stop"
  end
end
