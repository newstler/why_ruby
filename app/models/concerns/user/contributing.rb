# Scores a user's merged pull requests in repositories other people own.
module User::Contributing
  extend ActiveSupport::Concern

  TODAY_WINDOW = 24.hours

  Contribution = Data.define(:repository, :merged_count, :points)

  included do
    has_many :merged_pull_requests, dependent: :delete_all
    has_many :contribution_snapshots, dependent: :delete_all
  end

  # Counted repositories, highest points first.
  def contributions
    contributions_from(merged_pull_requests)
  end

  def recalculate_contributions!(now: Time.current)
    all = contributions
    today = contributions_from(merged_pull_requests.where(merged_at: (now - TODAY_WINDOW)..))

    update_columns(
      contribution_score: all.sum(&:points),
      contribution_score_today: today.sum(&:points),
      contributed_repos_count: all.size
    )
  end

  def record_contribution_snapshot!
    snapshot = contribution_snapshots.find_or_initialize_by(recorded_on: Date.current)
    snapshot.update!(
      stars: github_stars_sum.to_i,
      score: contribution_score,
      score_today: contribution_score_today,
      merged_prs_count: contributions.sum(&:merged_count),
      repos_count: contributed_repos_count
    )
  end

  private

  def contributions_from(pull_requests)
    counts = pull_requests.group(:contributed_repository_id).count

    ContributedRepository.countable.where(id: counts.keys)
      .reject { |repository| repository.owner_login.casecmp?(username.to_s) }
      .map { |repository| contribution_for(repository, counts.fetch(repository.id)) }
      .sort_by { |contribution| [ -contribution.points, contribution.repository.name_with_owner ] }
  end

  def contribution_for(repository, count)
    Contribution.new(repository:, merged_count: count, points: repository.points_for(count))
  end
end
