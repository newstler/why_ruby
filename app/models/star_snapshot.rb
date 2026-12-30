class StarSnapshot < ApplicationRecord
  belongs_to :project

  validates :stars, numericality: { greater_than_or_equal_to: 0 }
  validates :recorded_on, presence: true, uniqueness: { scope: :project_id }

  scope :chronological, -> { order(recorded_on: :asc) }
  scope :recent, -> { order(recorded_on: :desc) }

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
