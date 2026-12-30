# Scores a user's merged pull requests in repositories other people own.
module User::Contributing
  extend ActiveSupport::Concern

  TODAY_WINDOW = 24.hours

  Contribution = Data.define(:repository, :merged_count, :points, :last_merged_at, :gained)

  included do
    has_many :merged_pull_requests, dependent: :delete_all
    has_many :contribution_snapshots, dependent: :delete_all
    has_many :hidden_contributions, dependent: :delete_all
  end

  # Stars as shown to people: their own projects' plus their share of the ones they contributed to.
  def total_stars = total_github_stars + contribution_score

  def total_stars_gained = stars_gained.to_i + contribution_score_today

  # Counted repositories, highest points first, each with what it gained at the last scoring.
  # With +hidden+, the ones the person has hidden instead.
  def contributions(hidden: false)
    gains = gains_by_repository
    pull_requests = hidden ? hidden_pull_requests : shown_pull_requests
    contributions_from(pull_requests).map { |c| c.with(gained: gains.fetch(c.repository.id, 0)) }
  end

  def hide_contribution!(repository)
    hidden_contributions.find_or_create_by!(contributed_repository: repository)
    rescore_contributions!
    invalidate_map_cache
    forget_daily_stars
  end

  def unhide_contribution!(repository)
    hidden_contributions.where(contributed_repository: repository).delete_all
    rescore_contributions!
    invalidate_map_cache
    forget_daily_stars
  end

  def recalculate_contributions!(now: Time.current)
    all = contributions_from(shown_pull_requests)
    today = contributions_from(merged_today(shown_pull_requests, now))

    update_columns(
      contribution_score: all.sum(&:points).round,
      contribution_score_today: today.sum(&:points).round,
      contributed_prs_count: all.sum(&:merged_count),
      contributed_repos_count: all.size
    )
  end

  def record_contribution_snapshot!
    snapshot = contribution_snapshots.find_or_initialize_by(recorded_on: Date.current)
    snapshot.update!(
      stars: github_stars_sum.to_i,
      score: contribution_score,
      score_today: contribution_score_today,
      merged_prs_count: contributed_prs_count,
      repos_count: contributed_repos_count
    )
  end

  private

  def shown_pull_requests
    merged_pull_requests.where.not(contributed_repository_id: hidden_contributions.select(:contributed_repository_id))
  end

  def hidden_pull_requests
    merged_pull_requests.where(contributed_repository_id: hidden_contributions.select(:contributed_repository_id))
  end

  def merged_today(pull_requests, now) = pull_requests.where(merged_at: (now - TODAY_WINDOW)..)

  # As of the last sync, so that hiding something doesn't move the "today" window. A sync
  # older than that window has nothing from today left in it.
  def rescore_contributions! = recalculate_contributions!(now: scored_at)

  def scored_at
    contributions_synced_at&.after?(TODAY_WINDOW.ago) ? contributions_synced_at : Time.current
  end

  # Counted from the last sync, not from this moment, so the tiles agree with the stored total.
  def gains_by_repository
    return {} unless contribution_score_today.positive?

    contributions_from(merged_today(merged_pull_requests, scored_at))
      .to_h { |c| [ c.repository.id, c.points.round ] }
  end

  def contributions_from(pull_requests)
    by_repository = pull_requests.group(:contributed_repository_id)
    counts = by_repository.count
    latest = by_repository.maximum(:merged_at)

    ContributedRepository.countable.where(id: counts.keys)
      .reject { |repository| repository.owner_login.casecmp?(username.to_s) }
      .map { |repository| contribution_for(repository, counts.fetch(repository.id), latest.fetch(repository.id)) }
      .sort_by { |contribution| [ -contribution.points, contribution.repository.name_with_owner ] }
  end

  def contribution_for(repository, count, last_merged_at)
    Contribution.new(repository:, merged_count: count, points: repository.points_for(count), last_merged_at:, gained: 0)
  end
end
