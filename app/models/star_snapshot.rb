class StarSnapshot < ApplicationRecord
  belongs_to :project

  validates :stars, numericality: { greater_than_or_equal_to: 0 }
  validates :recorded_on, presence: true, uniqueness: { scope: :project_id }

  scope :chronological, -> { order(recorded_on: :asc) }
  scope :recent, -> { order(recorded_on: :desc) }

  # The latest two [date, stars] pairs of each project, newest first, keyed by project id.
  def self.latest_pairs(project_ids)
    ranked = where(project_id: project_ids).select(:project_id, :recorded_on, :stars,
      "ROW_NUMBER() OVER (PARTITION BY project_id ORDER BY recorded_on DESC) AS position")

    from(ranked, :star_snapshots).where("position <= 2").order(recorded_on: :desc)
      .pluck(:project_id, :recorded_on, :stars)
      .group_by(&:first)
      .transform_values { |rows| rows.map { |_, date, stars| [ date, stars ] } }
  end

  # The 26 weeks the cards chart, and a week before them to measure the first day against.
  HISTORY_WINDOW = 27.weeks

  # Records further apart than this don't say what was gained on the later day: the
  # repository was out of the sync in between.
  MAX_GAP = 1.week

  # Recent [date, stars] pairs for many projects in one query, oldest first, keyed by project id.
  def self.histories(projects)
    where(project_id: projects.map(&:id), recorded_on: HISTORY_WINDOW.ago.to_date..)
      .chronological
      .pluck(:project_id, :recorded_on, :stars)
      .group_by(&:first)
      .transform_values { |rows| rows.map { |_, date, stars| [ date, stars ] } }
  end
end
