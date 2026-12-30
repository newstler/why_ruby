# One repository that people here own or have contributed to, as the community's projects
# view lists it. Not a table: personal projects and contributed repositories are combined,
# one row per GitHub address.
#
# +owner+ is nil when the repository is a member's own project.
CommunityProject = Data.define(:key, :name, :owner, :url, :description, :stars, :history, :members) do
  # Stars gained between the last two records, as on profile cards.
  def gained
    return 0 if history.to_a.size < 2

    [ history[-1].last - history[-2].last, 0 ].max
  end
end

class CommunityProject
  # In menu order, the first one being the default.
  SORTS = %w[trending stars contributors recent az].freeze
  PER_PAGE = 20
  # Far beyond the last page, and still a number the database takes.
  LAST_POSSIBLE_PAGE = 1_000_000

  ORDERS = {
    "stars" => [ "stars %s", "name COLLATE NOCASE" ],
    "trending" => [ "gain %s", "stars %s", "name COLLATE NOCASE" ],
    "contributors" => [ "people %s", "stars %s", "name COLLATE NOCASE" ],
    "recent" => [ "active_at %s", "stars %s" ],
    "az" => [ "name COLLATE NOCASE %s" ]
  }.freeze

  class << self
    # A page of the projects that +people+ own or contribute to, without those in +except+
    # (keys). Each lists all its visible members, not only the ones asked for: the owner of a
    # member's project first, then by merged pull requests.
    def page(people: User.visible, except: [], sort: SORTS.first, dir: "desc", page: 1, per: PER_PAGE)
      sort = SORTS.first unless SORTS.include?(sort)
      number = page.to_s.to_i.clamp(1, LAST_POSSIBLE_PAGE)
      grouped = grouped_sql(people, except:)
      listing = case sort
      when "trending" then with_gains(grouped)
      when "contributors" then with_people(grouped)
      else "SELECT * FROM (#{grouped})"
      end
      keys = select_values("#{listing} ORDER BY #{order_sql(sort, dir)} LIMIT #{per.to_i} OFFSET #{(number - 1) * per.to_i}")
      total_count = select_values("SELECT COUNT(*) FROM (#{grouped})").first

      Kaminari.paginate_array(load(keys), total_count:).page(number).per(per)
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

    def order_sql(sort, dir)
      direction = dir == "asc" ? "ASC" : "DESC"

      [ *ORDERS.fetch(sort).map { |column| format(column, direction) }, "key" ].join(", ")
    end

    def grouped_sql(people, except:)
      having = ApplicationRecord.sanitize_sql([ "HAVING key NOT IN (?)", except.to_a ]) if except.present?

      "SELECT key, MAX(stars) AS stars, MAX(name) AS name, MAX(active_at) AS active_at, " \
        "MAX(project_id) AS project_id, MAX(repository_id) AS repository_id " \
        "FROM (#{entries_sql(people)}) GROUP BY key #{having}"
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
        "projects.name AS name", "projects.pushed_at AS active_at", "0 AS merged"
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
          "MAX(merged_pull_requests.merged_at) AS active_at", "COUNT(*) AS merged"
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
        "SELECT key, stars, name, COALESCE(project_gains.gain, repository_gains.gain, 0) AS gain " \
        "FROM (#{grouped}) listed " \
        "LEFT JOIN project_gains ON project_gains.id = listed.project_id " \
        "LEFT JOIN repository_gains ON repository_gains.id = listed.repository_id"
    end

    # What each record gained between its last two snapshots of the past week.
    def gains_sql(snapshots, column)
      ranked = snapshots.where(recorded_on: 1.week.ago.to_date..).select(
        "#{column} AS id", "stars",
        "ROW_NUMBER() OVER (PARTITION BY #{column} ORDER BY recorded_on DESC) AS position"
      )

      "SELECT id, MAX(stars) FILTER (WHERE position = 1) - MAX(stars) FILTER (WHERE position = 2) AS gain " \
        "FROM (#{ranked.to_sql}) WHERE position <= 2 GROUP BY id"
    end

    # The records behind +keys+, in that order, fetched together.
    def load(keys)
      return [] if keys.empty?

      sql = ApplicationRecord.sanitize_sql([ "SELECT key, user_id, project_id, repository_id, stars, merged " \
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
        build(key, source, members, histories[source.id], rows.map { |row| row["stars"] }.max)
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

    def build(key, source, members, history, stars)
      if source.is_a?(Project)
        new(key:, name: source.name, owner: nil, url: source.github_url, description: source.description,
          stars:, history:, members:)
      else
        owner, name = source.name_with_owner.split("/", 2)
        new(key:, name:, owner:, url: source.url, description: source.description,
          stars:, history:, members:)
      end
    end
  end
end
