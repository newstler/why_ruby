# One user's contribution numbers on one day, kept for charts.
class ContributionSnapshot < ApplicationRecord
  belongs_to :user

  scope :chronological, -> { order(recorded_on: :asc) }
end
