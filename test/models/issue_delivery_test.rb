require "test_helper"
require "webmock/minitest"

class IssueDeliveryTest < ActiveSupport::TestCase
  API = "https://api.resend.com"

  setup do
    travel_to Time.zone.local(2026, 12, 31, 12)
    Setting.instance.update!(resend_api_key: "re_test", resend_segment_id: "seg_1")
    @issue = Issue.build_recap!(author: users(:admin_user))
    @issue.post.update!(published: true)
    @member = users(:user_with_testimonial)

    stub_request(:get, "#{API}/contacts").with(query: hash_including("limit" => "100"))
      .to_return do |request|
        data = if request.uri.query_values["segment_id"]
          [ { id: "c2", email: "gone@example.com", unsubscribed: false } ]
        else
          [ { id: "c1", email: @member.email, unsubscribed: true },
            { id: "c2", email: "gone@example.com", unsubscribed: false } ]
        end
        { status: 200, body: { data:, has_more: false }.to_json }
      end
    stub_request(:any, %r{\A#{API}/(contact-properties|contacts/|contacts\z)}).to_return(status: 200, body: "{}")
    stub_request(:post, "#{API}/broadcasts").to_return(status: 200, body: { id: "bc_1" }.to_json)
    stub_request(:post, "#{API}/broadcasts/bc_1/send").to_return(status: 200, body: "{}")
  end

  test "sync never re-subscribes, adds new members and removes the others" do
    @issue.sync_contacts!

    assert_requested(:patch, "#{API}/contacts/#{ERB::Util.url_encode(@member.email)}") do |request|
      !JSON.parse(request.body).key?("unsubscribed")
    end
    assert_requested :post, "#{API}/contacts", times: User.news_audience.count - 1
    assert_requested :delete, "#{API}/contacts/gone%40example.com/segments/seg_1"
  end

  test "sends one broadcast, with merge tags, only once" do
    @issue.send_broadcast!

    assert_equal "bc_1", @issue.reload.resend_broadcast_id
    assert @issue.sent_at
    assert_requested(:post, "#{API}/broadcasts") do |request|
      body = JSON.parse(request.body)
      body["html"].include?("{{{contact.recap_line") && body["text"].include?("{{{RESEND_UNSUBSCRIBE_URL}}}")
    end
    assert_raises(Issue::AlreadySent) { @issue.send_broadcast! }
    assert_requested :post, "#{API}/broadcasts/bc_1/send", times: 1
  end

  test "a failure before the broadcast exists can be retried" do
    stub_request(:post, "#{API}/broadcasts").to_return(status: 422, body: { message: "bad from" }.to_json)

    assert_raises(ResendClient::Error) { @issue.send_broadcast! }
    assert_nil @issue.reload.sent_at
    assert_match "bad from", @issue.send_error
  end

  test "checking contacts syncs without creating a broadcast" do
    @issue.check_contacts!

    assert @issue.contacts_synced_at
    assert_not_requested :post, "#{API}/broadcasts"
  end

  test "a failed send is retried on the same broadcast" do
    stub_request(:post, "#{API}/broadcasts/bc_1/send").to_return({ status: 500, body: "{}" }, { status: 200, body: "{}" })
    stub_request(:get, "#{API}/broadcasts/bc_1").to_return(status: 200, body: { status: "draft" }.to_json)

    assert_raises(ResendClient::Error) { @issue.send_broadcast! }
    assert_nil @issue.reload.sent_at

    @issue.send_broadcast!
    assert @issue.sent_at
    assert_requested :post, "#{API}/broadcasts", times: 1
  end

  test "a retry does not send a broadcast that already left" do
    @issue.update!(resend_broadcast_id: "bc_1")
    stub_request(:get, "#{API}/broadcasts/bc_1").to_return(status: 200, body: { status: "sent" }.to_json)

    @issue.send_broadcast!

    assert @issue.sent_at
    assert_not_requested :post, "#{API}/broadcasts/bc_1/send"
  end

  test "a claim left by a killed process expires" do
    @issue.update!(sending_started_at: 1.minute.ago)
    assert_raises(Issue::AlreadySent) { @issue.send_broadcast! }

    @issue.update!(sending_started_at: 1.hour.ago)
    @issue.send_broadcast!
    assert @issue.sent_at
  end

  test "a test goes the way the real send does, to one address only" do
    stub_test_segment(contact: { status: 404, body: { message: "not found" }.to_json },
      in_segment: [ { id: "c9", email: "someone-else@example.com" } ])

    @issue.send_test_broadcast!(to: @member.email, as: @member)

    assert_requested(:post, "#{API}/contacts") do |request|
      body = JSON.parse(request.body)
      body["email"] == @member.email && body["segments"] == [ { "id" => "seg_test" } ] && body["properties"]["recap_line"].present?
    end
    assert_requested :delete, "#{API}/contacts/someone-else%40example.com/segments/seg_test"
    assert_requested(:post, "#{API}/broadcasts") do |request|
      body = JSON.parse(request.body)
      body["segment_id"] == "seg_test" && body["subject"].start_with?("[Test] ") &&
        body["html"].include?("{{{contact.recap_line") && body["html"].include?("{{{RESEND_UNSUBSCRIBE_URL}}}")
    end
    assert_requested :post, "#{API}/broadcasts/bc_1/send"
    assert_nil @issue.reload.sent_at
    assert_nil @issue.resend_broadcast_id
    assert_equal "seg_1", Setting.instance.resend_segment_id
  end

  test "a test refreshes a contact already in Resend without re-subscribing it" do
    stub_test_segment(contact: { status: 200, body: { id: "c1", email: @member.email, unsubscribed: false }.to_json })

    @issue.send_test_broadcast!(to: @member.email, as: @member)

    assert_requested(:patch, "#{API}/contacts/#{ERB::Util.url_encode(@member.email)}") do |request|
      !JSON.parse(request.body).key?("unsubscribed")
    end
    assert_requested :post, "#{API}/contacts/#{ERB::Util.url_encode(@member.email)}/segments/seg_test"
  end

  test "a test to an unsubscribed address says so instead of sending nothing" do
    stub_test_segment(contact: { status: 200, body: { id: "c1", email: @member.email, unsubscribed: true }.to_json })

    error = assert_raises(Issue::Error) { @issue.send_test_broadcast!(to: @member.email, as: @member) }

    assert_match "unsubscribed", error.message
    assert_not_requested :post, "#{API}/broadcasts"
  end

  test "an unpublished article is not sent" do
    @issue.post.update!(published: false)

    assert_raises(Issue::NotPublished) { @issue.send_broadcast! }
  end

  private

  def stub_test_segment(contact:, in_segment: [])
    stub_request(:get, "#{API}/segments").with(query: hash_including("limit" => "100"))
      .to_return(status: 200, body: { data: [ { id: "seg_test", name: "Test send" } ], has_more: false }.to_json)
    stub_request(:get, "#{API}/contacts").with(query: hash_including("segment_id" => "seg_test"))
      .to_return(status: 200, body: { data: in_segment, has_more: false }.to_json)
    stub_request(:get, "#{API}/contacts/#{ERB::Util.url_encode(@member.email)}").to_return(contact)
  end
end
