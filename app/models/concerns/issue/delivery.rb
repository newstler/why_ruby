# Sends an issue: a test through the normal mailer, or once to everyone as a Resend Broadcast.
module Issue::Delivery
  extend ActiveSupport::Concern

  SEGMENT_NAME = "Receive news"
  TEST_SEGMENT_NAME = "Test send"
  CONTACT_PROPERTIES = %w[recap_line profile_url].freeze
  # Filled in by Resend for each contact. The fallbacks are for a contact with no value.
  MERGE_TAGS = {
    first_name: "{{{contact.first_name|there}}}",
    recap_line: "{{{contact.recap_line|#{I18n.t('users.recap_line.none', locale: :en)}}}}",
    profile_url: "{{{contact.profile_url|https://rubycommunity.org}}}",
    unsubscribe_url: "{{{RESEND_UNSUBSCRIBE_URL}}}"
  }.freeze

  CLAIM_LASTS = 15.minutes

  class Error < StandardError; end
  class AlreadySent < StandardError; end
  class NotPublished < StandardError; end

  # A copy to one address, filled in with +as+'s own name and numbers.
  def test_email(to:, as:)
    NewsletterMailer.issue(self, to:, personal: as ? as.news_personalization : MERGE_TAGS)
  end

  # A test that goes the way the real send does: contact, merge tags, Resend's own
  # unsubscribe link and webhook. Its segment holds +to+ and nobody else.
  def send_test_broadcast!(to:, as:)
    client = ResendClient.new
    segment = find_or_create_segment!(client, TEST_SEGMENT_NAME)
    ensure_contact_properties!(client)
    put_test_contact!(client, segment, to:, as:)

    broadcast = create_broadcast(client, segment:, subject: "[Test] #{sections['subject']}", name: "Test: #{post.title}")
    client.post("/broadcasts/#{broadcast}/send")
  end

  # Makes the Resend segment hold exactly the people who receive news.
  def sync_contacts!(client = ResendClient.new)
    segment = ensure_segment!(client)
    ensure_contact_properties!(client)

    existing = client.list("/contacts").index_by { _1["email"].to_s.downcase }
    in_segment = client.list("/contacts", segment_id: segment).map { _1["email"].to_s.downcase }.to_set
    audience = User.news_contacts

    audience.each do |contact|
      email = contact[:email].downcase

      if existing[email]
        # Never with "unsubscribed": that is the reader's to set.
        client.patch(ResendClient.contact_path(existing[email]["email"]), contact.except(:email))
        client.post("#{ResendClient.contact_path(existing[email]['email'])}/segments/#{segment}") unless in_segment.include?(email)
      else
        client.post("/contacts", contact.merge(unsubscribed: false, segments: [ { id: segment } ]))
      end
    end

    (in_segment - audience.map { _1[:email].downcase }).each do |email|
      client.delete("#{ResendClient.contact_path(email)}/segments/#{segment}")
    end
  end

  # The sync alone, leaving its failure where the admin page shows it.
  def check_contacts!
    sync_contacts!
    update_columns(send_error: nil, contacts_synced_at: Time.current)
  rescue => e
    update_columns(send_error: e.message, contacts_synced_at: nil)
    raise
  end

  # Safe to run again after a failure or a killed process: "sent" is only recorded once
  # Resend accepts the send, and a broadcast already there is reused, never rebuilt.
  def send_broadcast!
    raise NotPublished unless post.published?
    raise AlreadySent unless claim_sending

    begin
      client = ResendClient.new
      resend_broadcast_id ? resume_broadcast(client) : create_and_send_broadcast(client)
      update!(sent_at: Time.current, sending_started_at: nil, send_error: nil)
    rescue => e
      update_columns(send_error: e.message, sending_started_at: nil)
      raise
    end
  end

  private

  # Claimed in one statement, so that two sends at once can't both go through. An old
  # claim is from a process that died.
  def claim_sending
    free = self.class.where(id:, sent_at: nil)
      .merge(self.class.where(sending_started_at: nil).or(self.class.where(sending_started_at: ...CLAIM_LASTS.ago)))
    return false unless free.update_all(sending_started_at: Time.current) == 1

    reload
  end

  def create_and_send_broadcast(client)
    sync_contacts!(client)
    broadcast = create_broadcast(client, segment: Setting.get(:resend_segment_id), subject: sections["subject"], name: post.title)
    update!(resend_broadcast_id: broadcast)
    client.post("/broadcasts/#{resend_broadcast_id}/send")
  end

  # The new broadcast's id; nothing has left yet.
  def create_broadcast(client, segment:, subject:, name:)
    mail = NewsletterMailer.issue(self, to: "everyone@example.com", personal: MERGE_TAGS)
    client.post("/broadcasts", segment_id: segment, from: ResendClient.from, subject:, name:,
      html: mail.html_part.decoded, text: mail.text_part.decoded).fetch("id")
  end

  def put_test_contact!(client, segment, to:, as:)
    personal = as.news_personalization
    attributes = { first_name: personal[:first_name] || "there", properties: personal.slice(:recap_line, :profile_url) }
    path = ResendClient.contact_path(to)
    existing = find_contact(client, path)

    # Resend would skip them without a word.
    raise Issue::Error, I18n.t("issues.delivery.test_unsubscribed", email: to) if existing && existing["unsubscribed"]

    client.list("/contacts", segment_id: segment).map { _1["email"] }.reject { _1.casecmp?(to) }.each do |other|
      client.delete("#{ResendClient.contact_path(other)}/segments/#{segment}")
    end

    if existing
      client.patch(path, attributes)
      client.post("#{path}/segments/#{segment}")
    else
      client.post("/contacts", attributes.merge(email: to, unsubscribed: false, segments: [ { id: segment } ]))
    end
  end

  def find_contact(client, path)
    client.get(path)
  rescue ResendClient::Error => e
    raise unless e.status == 404
  end

  def find_or_create_segment!(client, name)
    client.list("/segments").find { _1["name"] == name }&.fetch("id") || client.post("/segments", name:).fetch("id")
  end

  # Anything but a draft has already left, or was stopped by hand.
  def resume_broadcast(client)
    status = client.get("/broadcasts/#{resend_broadcast_id}")["status"]
    raise Error, "The broadcast was canceled in Resend" if status == "canceled"

    client.post("/broadcasts/#{resend_broadcast_id}/send") if status == "draft"
  end

  def ensure_segment!(client)
    Setting.get(:resend_segment_id) || client.post("/segments", name: SEGMENT_NAME).fetch("id").tap do |segment|
      Setting.instance.update!(resend_segment_id: segment)
    end
  end

  def ensure_contact_properties!(client)
    existing = client.get("/contact-properties").fetch("data", []).map { _1["key"] }

    (CONTACT_PROPERTIES - existing).each { client.post("/contact-properties", key: _1, type: "string") }
  end
end
