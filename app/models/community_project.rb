# One repository that people here own or have contributed to, as the community's projects
# view lists it. Not a table: personal projects and contributed repositories are combined,
# one row per GitHub address.
#
# +owner+ and +name+ are the two halves of that address.
CommunityProject = Data.define(:key, :name, :owner, :url, :description, :stars, :history, :members, :active_at, :trending_days) do
  # Stars gained between the last two records, as long as the later one is no older than
  # yesterday's. The "trending" sort reads the same rule from the database.
  def gained
    (since, before), (date, after) = history.to_a.last(2)
    return 0 unless date && date >= Date.yesterday && date - StarSnapshot::MAX_GAP <= since

    [ after - before, 0 ].max
  end

  # What the sort goes by: a number, or for recent activity the day of it.
  def ranking_value(sort)
    case sort
    when "trending" then gained
    when "most_trending" then trending_days
    when "stars" then stars
    when "contributors" then members.size
    when "recent" then active_at&.to_date
    end
  end
end

class CommunityProject
  include CommunityProject::Trending

  # In the order of the award rows, the first one being the default.
  SORTS = %w[trending most_trending stars contributors recent].freeze
  PER_PAGE = 20
  # Far beyond the last page, and still a number the database takes.
  LAST_POSSIBLE_PAGE = 1_000_000

  ORDERS = {
    "most_trending" => [ "days DESC", "stars DESC", "name COLLATE NOCASE" ],
    "stars" => [ "stars DESC", "name COLLATE NOCASE" ],
    "trending" => [ "gain DESC", "stars DESC", "name COLLATE NOCASE" ],
    "contributors" => [ "people DESC", "stars DESC", "name COLLATE NOCASE" ],
    "recent" => [ "active_at DESC", "stars DESC" ]
  }.freeze

  class << self
    # A page of the projects that +people+ own or contribute to, without those in +except+
    # (keys). Each lists all its visible members, not only the ones asked for: the owner of a
    # member's project first, then by merged pull requests.
    def page(people: User.visible, except: [], sort: SORTS.first, page: 1, per: PER_PAGE)
      sort = SORTS.first unless SORTS.include?(sort)
      number = page.to_s.to_i.clamp(1, LAST_POSSIBLE_PAGE)
      grouped = grouped_sql(people, except:)
      keys = ranked_keys(grouped, sort, limit: per, offset: (number - 1) * per.to_i)
      total_count = select_values("SELECT COUNT(*) FROM (#{grouped})").first

      Kaminari.paginate_array(load(keys), total_count:).page(number).per(per)
    end

    # Who leads each sort among the projects of +people+; nil where none has anything to show.
    def leaders(people: User.visible)
      grouped = grouped_sql(people, except: nil)
      keys = SORTS.to_h { |sort| [ sort, ranked_keys(grouped, sort, limit: 1).first ] }
      projects = load(keys.values.compact.uniq).index_by(&:key)

      keys.to_h do |sort, key|
        leader = projects[key]
        value = leader&.ranking_value(sort)
        [ sort, (leader if value && value != 0) ]
      end
    end

    # Keys of every project +people+ own or contribute to.
    def keys(people:)
      select_values("SELECT DISTINCT key FROM (#{entries_sql(people)})")
    end

    # Ids of the people who have at least one listed project.
    def member_ids
      select_values("SELECT DISTINCT user_id FROM (#{entries_sql(User.visible)})").to_set
    end

    private

    def select_values(sql) = ApplicationRecord.connection.select_values(sql)

    def ranked_keys(grouped, sort, limit:, offset: 0)
      listing = case sort
      when "trending" then with_gains(grouped)
      when "contributors" then with_people(grouped)
      else "SELECT * FROM (#{grouped})"
      end

      select_values("#{listing} ORDER BY #{order_sql(sort)} LIMIT #{limit.to_i} OFFSET #{offset.to_i}")
    end

    def order_sql(sort) = [ *ORDERS.fetch(sort), "key" ].join(", ")

    # The projects +people+ have a part in, one row per address. Who was asked for chooses the
    # rows; what they are sorted by comes from every visible member, as on the cards.
    def grouped_sql(people, except:)
      asked = "WHERE key IN (SELECT key FROM (#{entries_sql(people)}))" unless people.to_sql == User.visible.to_sql
      having = ApplicationRecord.sanitize_sql([ "HAVING key NOT IN (?)", except.to_a ]) if except.present?

      "SELECT key, MAX(stars) AS stars, MAX(name) AS name, MAX(active_at) AS active_at, MAX(days) AS days, " \
        "MAX(project_id) AS project_id, MAX(repository_id) AS repository_id " \
        "FROM (#{entries_sql(User.visible)}) #{asked} GROUP BY key #{having}"
    end

    # One row per person and repository: their own projects, then what they contributed to.
    def entries_sql(people)
      ids = people.merge(User.visible).reorder(nil).select(:id)

      "#{own_entries(ids).to_sql} UNION ALL #{contributed_entries(ids).to_sql}"
    end

    def own_entries(ids)
      Project.visible.where(user_id: ids).select(
        "LOWER(projects.github_url) AS key", "projects.user_id AS user_id",
        "projects.id AS project_id", "NULL AS repository_id", "projects.stars AS stars",
        "projects.name AS name", "projects.pushed_at AS active_at", "0 AS merged",
        "projects.trending_days_count AS days"
      )
    end

    def contributed_entries(ids)
      name = "contributed_repositories.name_with_owner"
      key = "LOWER('https://github.com/' || #{name})"
      hidden_by_contributor = HiddenContribution
        .where("hidden_contributions.user_id = merged_pull_requests.user_id")
        .where("hidden_contributions.contributed_repository_id = merged_pull_requests.contributed_repository_id")

      MergedPullRequest.joins(:contributed_repository, :user)
        .merge(ContributedRepository.countable)
        .where(user_id: ids)
        .where.not(hidden_by_contributor.arel.exists)
        .where("LOWER(SUBSTR(#{name}, 1, INSTR(#{name}, '/') - 1)) != LOWER(users.username)")
        # A project its owner hid stays out, whoever else worked on it.
        .where("#{key} NOT IN (?)", Project.hidden.select("LOWER(github_url)"))
        .group(:user_id, :contributed_repository_id)
        .select(
          "#{key} AS key", "merged_pull_requests.user_id AS user_id",
          "NULL AS project_id", "contributed_repositories.id AS repository_id",
          "contributed_repositories.stars AS stars", "SUBSTR(#{name}, INSTR(#{name}, '/') + 1) AS name",
          "MAX(merged_pull_requests.merged_at) AS active_at", "COUNT(*) AS merged",
          "contributed_repositories.trending_days_count AS days"
        )
    end

    # The grouped rows with how many people each card shows, whoever was asked for.
    def with_people(grouped)
      "SELECT * FROM (#{grouped}) listed JOIN " \
        "(SELECT key, COUNT(DISTINCT user_id) AS people FROM (#{entries_sql(User.visible)}) GROUP BY key) counted USING (key)"
    end

    # The grouped rows with what each gained, from its own history when it is a member's project.
    def with_gains(grouped)
      "WITH project_gains AS MATERIALIZED (#{gains_sql(StarSnapshot, :project_id)}), " \
        "repository_gains AS MATERIALIZED (#{gains_sql(RepositoryStarSnapshot, :contributed_repository_id)}) " \
        "SELECT key, stars, name, " \
        "COALESCE(CASE WHEN listed.project_id IS NULL THEN repository_gains.gain ELSE project_gains.gain END, 0) AS gain " \
        "FROM (#{grouped}) listed " \
        "LEFT JOIN project_gains ON project_gains.id = listed.project_id " \
        "LEFT JOIN repository_gains ON repository_gains.id = listed.repository_id"
    end

    # What each record gained, by the rule of +gained+: between its last two snapshots, no
    # further apart than MAX_GAP, the later one no older than yesterday's. Never below zero.
    # The "+" keeps SQLite from walking the whole (record, day) index to partition: it finds the
    # recent days by their own index instead, a fraction of the rows.
    def gains_sql(snapshots, column)
      gap = StarSnapshot::MAX_GAP
      partition = snapshots == StarSnapshot ? "+#{column}" : column
      ranked = snapshots.where(recorded_on: (Date.yesterday - gap)..).select(
        "#{column} AS id", "stars", "recorded_on",
        "ROW_NUMBER() OVER (PARTITION BY #{partition} ORDER BY recorded_on DESC) AS position"
      )
      latest = "MAX(recorded_on) FILTER (WHERE position = 1)"
      previous = "MAX(recorded_on) FILTER (WHERE position = 2)"
      gain = "MAX(MAX(stars) FILTER (WHERE position = 1) - MAX(stars) FILTER (WHERE position = 2), 0)"
      current = ApplicationRecord.sanitize_sql([
        "#{latest} >= ? AND julianday(#{latest}) - julianday(#{previous}) <= ?", Date.yesterday, gap.in_days.to_i
      ])

      "SELECT id, CASE WHEN #{current} THEN #{gain} END AS gain " \
        "FROM (#{ranked.to_sql}) WHERE position <= 2 GROUP BY id"
    end

    # The records behind +keys+, in that order, fetched together.
    def load(keys)
      return [] if keys.empty?

      sql = ApplicationRecord.sanitize_sql([ "SELECT key, user_id, project_id, repository_id, stars, merged, active_at, days " \
        "FROM (#{entries_sql(User.visible)}) WHERE key IN (?)", keys ])
      entries = ApplicationRecord.connection.select_all(sql).to_a.group_by { |row| row["key"] }

      projects = Project.where(id: ids_in(entries, "project_id")).index_by(&:id)
      repositories = ContributedRepository.where(id: ids_in(entries, "repository_id")).index_by(&:id)
      users = User.where(id: ids_in(entries, "user_id")).index_by(&:id)
      histories = StarSnapshot.histories(projects.values)
        .merge(RepositoryStarSnapshot.histories(repositories.values))

      keys.filter_map do |key|
        rows = entries[key]
        next unless rows

        members = members_of(rows, users)
        project = rows.filter_map { |row| projects[row["project_id"]] }.max_by(&:stars)
        source = project || repositories.fetch(rows.first["repository_id"])

        # The larger of the two counts when both sources have it, as the sort uses.
        active_at = rows.filter_map { |row| row["active_at"] }.max

        build(key, source, members, histories[source.id], rows.map { |row| row["stars"] }.max,
          active_at && Time.zone.parse(active_at.to_s), rows.map { |row| row["days"] }.max)
      end
    end

    # A person has two rows when the project is theirs and they also merged into it.
    def members_of(rows, users)
      rows.group_by { |row| users.fetch(row["user_id"]) }
        .sort_by do |user, own_rows|
          owner = own_rows.any? { |row| row["project_id"] }
          [ owner ? 0 : 1, -own_rows.sum { |row| row["merged"] }, -user.total_stars, user.username ]
        end
        .map(&:first)
    end

    def ids_in(entries, column) = entries.values.flatten.filter_map { |row| row[column] }.uniq

    def build(key, source, members, history, stars, active_at, trending_days)
      url = source.is_a?(Project) ? source.github_url : source.url
      owner, name = url.split("/").last(2)

      new(key:, name:, owner:, url:, description: source.description, stars:, history:, members:, active_at:, trending_days:)
    end
  end
end
