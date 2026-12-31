# Days each project spent first in "Trending today", stored on the records behind it.
module CommunityProject::Trending
  extend ActiveSupport::Concern

  class_methods do
    # Each day has a leader: the listed project that gained the most stars, the larger total
    # winning a tie. A member's project and a contributed repository at one address are one.
    def count_trending_days!
      days = select_rows(leading_days_sql).to_h

      ApplicationRecord.transaction do
        [ Project, ContributedRepository ].each { _1.where.not(trending_days_count: 0).update_all(trending_days_count: 0) }
        days.group_by(&:last).each do |count, pairs|
          keys = pairs.map(&:first)
          Project.where("LOWER(github_url) IN (?)", keys).update_all(trending_days_count: count)
          ContributedRepository.where("LOWER('https://github.com/' || name_with_owner) IN (?)", keys)
            .update_all(trending_days_count: count)
        end
      end
    end

    private

    def select_rows(sql) = ApplicationRecord.connection.select_rows(sql)

    # [key, days led] for every project that ever led.
    def leading_days_sql
      "WITH listed AS MATERIALIZED (SELECT key, stars FROM (#{grouped_sql(User.visible, except: nil)})), " \
        "daily AS (#{daily_gains_sql(StarSnapshot.joins(:project), :project_id, "LOWER(projects.github_url)")} " \
        "UNION ALL #{daily_gains_sql(RepositoryStarSnapshot.joins(:contributed_repository), :contributed_repository_id,
          "LOWER('https://github.com/' || contributed_repositories.name_with_owner)")}), " \
        "ranked AS (SELECT key, ROW_NUMBER() OVER (PARTITION BY recorded_on ORDER BY MAX(gain) DESC, listed.stars DESC, key) AS position " \
        "FROM daily JOIN listed USING (key) WHERE gain > 0 GROUP BY recorded_on, key) " \
        "SELECT key, COUNT(*) FROM ranked WHERE position = 1 GROUP BY key"
    end

    # What each record gained on each day it has a recent enough record to compare with.
    def daily_gains_sql(snapshots, column, key)
      window = "OVER (PARTITION BY #{column} ORDER BY recorded_on)"
      stars = "#{snapshots.klass.table_name}.stars"
      nightly = snapshots.select("#{key} AS key", "recorded_on",
        "#{stars} - LAG(#{stars}) #{window} AS gain",
        "julianday(recorded_on) - julianday(LAG(recorded_on) #{window}) AS gap")

      "SELECT key, recorded_on, gain FROM (#{nightly.to_sql}) WHERE gap <= #{StarSnapshot::MAX_GAP.in_days.to_i}"
    end
  end
end
