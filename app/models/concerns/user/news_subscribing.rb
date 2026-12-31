# Who receives news, what each of them is told about themselves, and telling Resend
# when they change their mind.
module User::NewsSubscribing
  extend ActiveSupport::Concern

  # People who asked not to be written to, though they have "Receive news" on.
  NEVER_EMAILED = %w[dhh matz pragdave amandaperino].freeze

  included do
    scope :news_audience, -> {
      with_email.where(unsubscribed_from_newsletter: false)
        .where.not("users.email LIKE ?", "%@users.noreply.github.com")
        .where("LOWER(users.username) NOT IN (?)", NEVER_EMAILED)
    }
  end

  class_methods do
    # Everyone's Resend contact, counting pull requests in one go.
    def news_contacts(year: 2026)
      merged = Issue.shown_pull_requests(Time.utc(year).all_year)
        .group_by { |(user_id, _), _| user_id }
        .transform_values { |rows| rows.sum(&:last) }

      news_audience.map do |user|
        personal = user.news_personalization(merged_prs: merged.fetch(user.id, 0))

        { email: user.email, first_name: personal[:first_name] || "there",
          properties: personal.slice(:recap_line, :profile_url) }
      end
    end
  end

  def needs_email? = !unsubscribed_from_newsletter? && email.blank? && unconfirmed_email.blank?

  def first_name = name.to_s.split.first

  def news_personalization(merged_prs: nil)
    # A private profile isn't open to a signed-out click, so say nothing about it.
    unless public?
      return { first_name: first_name, recap_line: I18n.t("users.recap_line.private"),
        profile_url: Issue.site_url(Rails.env.production? ? "/" : "/community"),
        unsubscribe_url: news_unsubscribe_url }
    end

    merged_prs ||= Issue.shown_pull_requests(Time.utc(2026).all_year)
      .sum { |(user_id, _), count| user_id == id ? count : 0 }

    { first_name: first_name, recap_line: recap_line(merged_prs:), profile_url: news_profile_url,
      unsubscribe_url: news_unsubscribe_url }
  end

  # Their year in a line, leaving out whatever there is none of.
  def recap_line(merged_prs:)
    parts = []
    parts << I18n.t("users.recap_line.merged", count: merged_prs, formatted: ActiveSupport::NumberHelper.number_to_delimited(merged_prs)) if merged_prs.positive?
    parts << I18n.t("users.recap_line.stars", count: total_stars, formatted: ActiveSupport::NumberHelper.number_to_delimited(total_stars)) if total_stars.positive?

    parts.presence&.join(I18n.t("users.recap_line.and")) || I18n.t("users.recap_line.none")
  end

  def news_profile_url
    Issue.site_url("/#{'community/' unless Rails.env.production?}#{to_param}")
  end

  def news_unsubscribe_url
    Issue.site_url(Rails.application.routes.url_helpers.newsletter_unsubscribe_path(newsletter_unsubscribe_token))
  end

  def sync_news_preference_later
    SyncNewsPreferenceJob.perform_later(self) if ResendClient.enabled? && email.present?
  end

  # A contact Resend doesn't have yet is created at the next send.
  def sync_news_preference!
    ResendClient.new.patch(ResendClient.contact_path(email), { unsubscribed: unsubscribed_from_newsletter })
  rescue ResendClient::Error => e
    raise unless e.status == 404
  end
end
