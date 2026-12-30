class Team < ApplicationRecord
  extend FriendlyId
  include Subscribable

  friendly_id :name, use: :slugged

  has_one_attached :logo

  has_many :memberships, dependent: :destroy
  has_many :users, through: :memberships
  has_many :chats, dependent: :destroy
  has_many :team_languages, dependent: :destroy
  has_many :languages, through: :team_languages
  has_many :articles, dependent: :destroy
  belongs_to :personal_owner, class_name: "User", optional: true, inverse_of: :personal_team

  attribute :remove_logo, :boolean, default: false
  after_save :purge_logo, if: :remove_logo

  validates :name, presence: true, uniqueness: true
  validates :slug, presence: true, uniqueness: true

  before_create :generate_api_key
  before_create :start_trial
  after_create :setup_default_language

  # Find or create a team for the given company name.
  # If company is blank, creates a personal team for the user.
  def self.find_or_create_for_user!(user)
    company = user.company.presence

    if company
      team = Team.find_by(name: company)
      unless team
        team = Team.create!(name: company)
      end

      unless user.member_of?(team)
        team.memberships.create!(user: user, role: "member")
      end

      team
    else
      personal_team_for!(user)
    end
  end

  # The team of someone without a company. Every sync asks for it, so it is made once.
  def self.personal_team_for!(user)
    team = user.personal_team || adopted_personal_team(user) || create_personal_team!(user)
    team.memberships.find_or_create_by!(user: user) { _1.role = "owner" }
    team
  end

  # A team made before owners were recorded, recognised by its name.
  def self.adopted_personal_team(user)
    names = personal_team_names(user)
    own = user.memberships.where(role: "owner").joins(:team)
      .find_by(teams: { name: names, personal_owner_id: nil })
    own&.team&.tap { _1.update!(personal_owner: user) }
  end

  def self.create_personal_team!(user)
    names = personal_team_names(user)
    name = names.find { |candidate| !Team.exists?(name: candidate) } || names.last
    Team.create!(name: name, personal_owner: user)
  end

  def self.personal_team_names(user)
    name = "#{user.display_name}'s Team"
    [ name, "#{name} (#{user.username})" ]
  end
  private_class_method :personal_team_for!, :adopted_personal_team, :create_personal_team!, :personal_team_names

  def total_chat_cost
    chats.sum(:total_cost)
  end

  def regenerate_api_key!
    update!(api_key: SecureRandom.hex(32))
  end

  def active_language_codes
    team_languages.active.joins(:language).pluck("languages.code")
  end

  def translation_target_codes(exclude:)
    active_language_codes - Array(exclude)
  end

  def enable_language!(language)
    tl = team_languages.find_or_initialize_by(language: language)
    tl.update!(active: true)
    tl
  end

  def disable_language!(language)
    tl = team_languages.find_by(language: language)
    tl&.update!(active: false)
    tl
  end

  def normalize_friendly_id(input)
    input.to_s.to_slug.transliterate(:cyrillic).transliterate.normalize.to_s.parameterize
  end

  def should_generate_new_friendly_id?
    name_changed? || slug.blank?
  end

  def resolve_friendly_id_conflict(candidates)
    base = candidates.first
    separator = friendly_id_config.sequence_separator
    counter = 2
    slug = "#{base}#{separator}#{counter}"
    scope = self.class.base_class.unscoped.where.not(id: id)
    while scope.exists?(slug: slug)
      counter += 1
      slug = "#{base}#{separator}#{counter}"
    end
    slug
  end

  private

  def purge_logo
    logo.purge_later
  end

  def generate_api_key
    self.api_key ||= SecureRandom.hex(32)
  end

  def start_trial
    trial_days = Setting.get(:trial_days) || 30
    return if trial_days.zero?

    self.subscription_status = "trialing"
    self.current_period_ends_at = trial_days.days.from_now
  end

  def setup_default_language
    language = Language.enabled.find_by(code: I18n.locale.to_s) || Language.english
    enable_language!(language) if language
  end
end
