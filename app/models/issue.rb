# A magazine issue: the figures and prose behind one article Post. The figures are
# computed once and stored, so a published issue does not change when the data does.
class Issue < ApplicationRecord
  include Issue::Figures
  include Issue::Drafting
  include Issue::Delivery

  CATEGORY = "Magazine"

  belongs_to :post

  # Whether /magazine/+slug+ is an issue; other posts in that category are ordinary ones.
  def self.at?(slug) = joins(:post).exists?(posts: { slug: })

  # Listings and comments link to the article, so its title and text follow the letter.
  def update_prose!(attributes)
    update!(sections: sections.merge(attributes.to_h.stringify_keys.slice(*Drafting::PROSE)))
    post.update!(content: sections["letter"]) if sections["letter"].present?
  end

  def preview_token = self.class.verifier.generate(id)

  def previewable_with?(token) = token.present? && self.class.verifier.verified(token) == id

  def self.verifier = Rails.application.message_verifier("issue_preview")

  # Where the article is read, for mail and admin links built outside a request.
  def article_url(**query)
    Issue.site_url(Rails.application.routes.url_helpers.magazine_path(post, **query))
  end

  def self.site_url(path)
    return "https://#{Rails.application.config.x.domains.community}#{path}" if Rails.env.production?

    options = Rails.application.config.action_mailer.default_url_options
    "http://#{[ options[:host], options[:port] ].compact.join(':')}#{path}"
  end

  def self.build_recap!(author:, year: 2026)
    period_start, period_end = Date.new(year, 1, 1), Date.new(year, 12, 31)
    existing = find_by(period_start:, period_end:)
    return existing if existing

    transaction do
      figures = compute_figures(period_start..period_end)
      sections = default_sections(figures)
      category = Category.find_or_create_by!(name: CATEGORY)
      post = author.posts.create!(
        title: I18n.t("issues.recap.title", year:), post_type: "article", category:,
        content: sections["letter"], summary: I18n.t("issues.recap.summary", year:)
      )
      create!(post:, period_start:, period_end:, figures:, sections:)
    end
  end
end
