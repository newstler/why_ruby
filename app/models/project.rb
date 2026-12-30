class Project < ApplicationRecord
  belongs_to :user
  has_many :star_snapshots, dependent: :destroy

  validates :name, presence: true
  validates :github_url, presence: true, uniqueness: { scope: :user_id }

  scope :visible, -> { where(hidden: false, archived: false) }
  scope :hidden, -> { where(hidden: true) }
  scope :archived, -> { where(archived: true) }
  scope :active, -> { where(archived: false) }
  scope :by_stars, -> { order(stars: :desc) }
  scope :by_pushed_at, -> { order(Arel.sql("CASE WHEN pushed_at IS NULL THEN 1 ELSE 0 END, pushed_at DESC")) }

  # Ensure topics is always an Array (fixtures/raw DB values may be Strings)
  def topics
    val = super
    val.is_a?(Array) ? val : (JSON.parse(val.to_s) rescue [])
  end

  def stars_gained
    (latest_on, latest), (previous_on, previous) = star_snapshots.recent.limit(2).pluck(:recorded_on, :stars)
    return 0 unless previous_on && latest_on - StarSnapshot::MAX_GAP <= previous_on
    [ latest - previous, 0 ].max
  end

  def record_snapshot!(force: false)
    snapshot = star_snapshots.find_or_initialize_by(recorded_on: Date.current)
    snapshot.update!(stars: stars) if snapshot.new_record? || force
    snapshot
  end
end
