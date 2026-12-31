require "test_helper"

class Webhooks::ResendControllerTest < ActionDispatch::IntegrationTest
  KEY = "0123456789abcdef0123456789abcdef"

  setup do
    Setting.instance.update!(resend_webhook_secret: "whsec_#{Base64.strict_encode64(KEY)}")
    @user = users(:user_with_testimonial)
    @body = { type: "contact.updated", data: { email: @user.email, unsubscribed: true } }.to_json
  end

  test "a signed unsubscribe turns Receive news off, on either domain" do
    host! "rubycommunity.org"
    post "/webhooks/resend", params: @body, headers: signed(@body)

    assert_response :ok
    assert @user.reload.unsubscribed_from_newsletter?
  end

  test "unsigned, forged and stale requests change nothing" do
    post "/webhooks/resend", params: @body, headers: { "CONTENT_TYPE" => "application/json" }
    assert_response :bad_request

    post "/webhooks/resend", params: @body.sub("true", "true "), headers: signed(@body)
    assert_response :bad_request

    post "/webhooks/resend", params: @body, headers: signed(@body, at: 1.hour.ago)
    assert_response :bad_request

    assert_not @user.reload.unsubscribed_from_newsletter?
  end

  test "a resubscribe event never turns news back on" do
    @user.update!(unsubscribed_from_newsletter: true)
    body = { type: "contact.updated", data: { email: @user.email, unsubscribed: false } }.to_json

    post "/webhooks/resend", params: body, headers: signed(body)

    assert @user.reload.unsubscribed_from_newsletter?
  end

  private

  def signed(body, at: Time.current)
    signature = Base64.strict_encode64(OpenSSL::HMAC.digest("SHA256", KEY, "msg_1.#{at.to_i}.#{body}"))
    { "CONTENT_TYPE" => "application/json", "svix-id" => "msg_1",
      "svix-timestamp" => at.to_i.to_s, "svix-signature" => "v1,#{signature}" }
  end
end
