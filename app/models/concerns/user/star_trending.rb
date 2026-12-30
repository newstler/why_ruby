# Stars each person earned per day, for the chart on community cards.
module User::StarTrending
  extend ActiveSupport::Concern

  DAYS = 26 * 7

  # +own+ and +contributed+ hold one number per day, from +first_day+ to today.
  Trend = Data.define(:first_day, :own, :contributed)

  class_methods do
    # As +daily_stars_earned+, for the listings: working it out is most of their load time,
    # so each person's is kept for an hour.
    def listed_daily_stars_earned(users)
      by_key = users.to_h { |user| [ daily_stars_cache_key(user.id), user ] }
      trends = Rails.cache.read_multi(*by_key.keys).transform_keys { |key| by_key.fetch(key).id }

      missing = by_key.values.reject { |user| trends.key?(user.id) }
      if missing.any?
        fresh = daily_stars_earned(missing)
        Rails.cache.write_multi(fresh.transform_keys { |id| daily_stars_cache_key(id) }, expires_in: 1.hour)
        trends.merge!(fresh)
      end

      trends
    end

    def daily_stars_cache_key(user_id) = [ "daily_stars_earned", user_id, Date.current ]

    # Trends for many people in a fixed number of queries, keyed by user id.
    def daily_stars_earned(users, first_day: Date.current - (DAYS - 1))
      days = (Date.current - first_day).to_i + 1
      trends = users.to_h { |user| [ user.id, Trend.new(first_day:, own: Array.new(days, 0), contributed: Array.new(days, 0)) ] }

      add_own_stars(trends)
      add_contributed_stars(trends, users)
      trends
    end

    # Each day since gains were first recorded has a leader: whoever earned the most stars
    # that day, the larger total winning a tie. Stores how many days each person led.
    def count_trending_days!
      first_snapshot = StarSnapshot.minimum(:recorded_on)
      return unless first_snapshot

      users = visible.to_a
      totals = users.to_h { |user| [ user.id, user.total_stars ] }
      trends = daily_stars_earned(users, first_day: first_snapshot + 1)
      leaders = (0...(Date.current - first_snapshot).to_i).filter_map do |day|
        id, stars = trends.map { |id, trend| [ id, trend.own[day] + trend.contributed[day] ] }
          .max_by { |id, stars| [ stars, totals[id] ] }
        id if stars&.positive?
      end

      transaction do
        where.not(trending_days_count: 0).update_all(trending_days_count: 0)
        leaders.tally.group_by(&:last).each do |count, pairs|
          where(id: pairs.map(&:first)).update_all(trending_days_count: count)
        end
      end
    end

    private

    # What visible projects gained between one night's snapshot and the next.
    def add_own_stars(trends)
      return if trends.empty?

      first_day = trends.values.first.first_day
      nightly = StarSnapshot.joins(:project).merge(Project.visible)
        .where(projects: { user_id: trends.keys }, recorded_on: (first_day - 1.week)..)
        .select("projects.user_id AS user_id, recorded_on",
          "star_snapshots.stars - LAG(star_snapshots.stars) OVER (PARTITION BY project_id ORDER BY recorded_on) AS gain",
          "julianday(recorded_on) - julianday(LAG(recorded_on) OVER (PARTITION BY project_id ORDER BY recorded_on)) AS gap")

      StarSnapshot.from(nightly, :nightly).where("gain > 0 AND gap <= ? AND recorded_on >= ?", StarSnapshot::MAX_GAP.in_days, first_day)
        .group("user_id", "recorded_on").sum("gain")
        .each do |(user_id, date), gain|
          trend = trends.fetch(user_id)
          offset = (date.to_date - trend.first_day).to_i
          trend.own[offset] += gain if offset < trend.own.size
        end
    end

    # The share of a repository's stars earned by the pull requests merged each day, at
    # today's star counts, so that the days add up to the contribution score.
    def add_contributed_stars(trends, users)
      return if trends.empty?

      merged = MergedPullRequest
        .where(user_id: trends.keys, merged_at: trends.values.first.first_day.beginning_of_day..)
        .group(:user_id, :contributed_repository_id, Arel.sql("date(merged_at)")).count
      repositories = ContributedRepository.countable.where(id: merged.keys.map(&:second)).index_by(&:id)
      hidden = HiddenContribution.where(user_id: trends.keys).pluck(:user_id, :contributed_repository_id).to_set
      usernames = users.to_h { |user| [ user.id, user.username.to_s ] }

      merged.each do |(user_id, repository_id, date), count|
        repository = repositories[repository_id]
        next unless repository
        next if hidden.include?([ user_id, repository_id ]) || repository.owner_login.casecmp?(usernames.fetch(user_id))

        trend = trends.fetch(user_id)
        offset = (date.to_date - trend.first_day).to_i
        trend.contributed[offset] += repository.points_for(count) if offset < trend.contributed.size
      end
    end
  end

  private

  def forget_daily_stars = Rails.cache.delete(self.class.daily_stars_cache_key(id))
end
