# Unsubscribes made in Resend, so that "Receive news" follows them. Signed the Svix way.
class Webhooks::ResendController < ActionController::API
  TOLERANCE = 5.minutes

  def create
    body = request.raw_post
    return head :bad_request unless signed?(body)

    event = JSON.parse(body)
    # Only ever switches news off: switching it on is the member's own to do on the site.
    if event["type"] == "contact.updated" && event.dig("data", "unsubscribed") == true
      User.where("LOWER(email) = ?", event.dig("data", "email").to_s.downcase)
        .update_all(unsubscribed_from_newsletter: true, updated_at: Time.current)
    end

    head :ok
  rescue JSON::ParserError
    head :bad_request
  end

  private

  def signed?(body)
    secret = Setting.get(:resend_webhook_secret)
    id, timestamp, signatures = %w[svix-id svix-timestamp svix-signature].map { request.headers[_1].to_s }
    return false if secret.blank? || id.blank? || (Time.current.to_i - timestamp.to_i).abs > TOLERANCE

    key = Base64.decode64(secret.delete_prefix("whsec_"))
    expected = "v1,#{Base64.strict_encode64(OpenSSL::HMAC.digest('SHA256', key, "#{id}.#{timestamp}.#{body}"))}"

    signatures.split.any? { ActiveSupport::SecurityUtils.secure_compare(_1, expected) }
  end
end
