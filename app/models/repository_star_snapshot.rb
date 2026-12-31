# A contributed repository's stars on one day. StarSnapshot does the same for personal projects.
class RepositoryStarSnapshot < ApplicationRecord
  belongs_to :contributed_repository

  # One row per countable repository per day, keeping only what the charts show. Given
  # +refreshed_since+, stars left over from an earlier day are not recorded as that day's.
  def self.record!(on: Date.current, refreshed_since: nil)
    where(recorded_on: ...StarSnapshot::HISTORY_WINDOW.ago.to_date).delete_all

    repositories = ContributedRepository.countable
    repositories = repositories.where(refreshed_at: refreshed_since..) if refreshed_since

    repositories.pluck(:id, :stars).each_slice(1000) do |slice|
      upsert_all(
        slice.map { |id, stars| { contributed_repository_id: id, recorded_on: on, stars: } },
        unique_by: [ :contributed_repository_id, :recorded_on ], update_only: [ :stars ]
      )
    end
  end

  # As StarSnapshot.histories, keyed by repository id.
  def self.histories(repositories)
    where(contributed_repository_id: repositories.map(&:id), recorded_on: StarSnapshot::HISTORY_WINDOW.ago.to_date..)
      .order(:recorded_on)
      .pluck(:contributed_repository_id, :recorded_on, :stars)
      .group_by(&:first)
      .transform_values { |rows| rows.map { |_, date, stars| [ date, stars ] } }
  end
end
