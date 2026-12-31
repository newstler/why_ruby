require "test_helper"

class NewsletterMailerTest < ActionMailer::TestCase
  test "names the leader of every people ranking the article shows" do
    travel_to Time.zone.local(2026, 12, 31, 12)
    leader = users(:user_with_testimonial)
    leader.update_columns(trending_days_count: 47)
    issue = Issue.build_recap!(author: users(:admin_user))

    mail = issue.test_email(to: "owner@example.com", as: leader)

    assert_equal leader, issue.people_rows("most_trending", limit: 1).first.user
    label = I18n.t("users.awards.most_trending")
    assert_match label, mail.html_part.decoded
    assert_match "#{label}: #{leader.display_name}", mail.text_part.decoded
  end

  test "the unsubscribe link of a test send unsubscribes, for public and private profiles" do
    travel_to Time.zone.local(2026, 12, 31, 12)
    issue = Issue.build_recap!(author: users(:admin_user))
    user = users(:user_with_testimonial)

    [ true, false ].each do |visible|
      user.update!(public: visible)
      mail = issue.test_email(to: "owner@example.com", as: user)
      token = mail.text_part.decoded[%r{/newsletter/unsubscribe/(\S+)}, 1]

      assert token, "no unsubscribe link"
      assert_equal user, User.find_signed(token, purpose: :newsletter_unsubscribe)
    end
  end

  test "test send carries the reader's own name, stats and profile" do
    travel_to Time.zone.local(2026, 12, 31, 12)
    issue = Issue.build_recap!(author: users(:admin_user))
    user = users(:user_with_testimonial)

    mail = issue.test_email(to: "owner@example.com", as: user)

    assert_equal [ "owner@example.com" ], mail.to
    assert_match "Ruby", mail.html_part.decoded
    assert_match "See your stats", mail.html_part.decoded
    assert_match "Happy New Year 2027", mail.html_part.decoded
    assert_match user.to_param, mail.html_part.decoded
    assert_no_match(/\{\{\{/, mail.html_part.decoded)
    assert_match "Read the 2026 Recap", mail.text_part.decoded
  end
end
