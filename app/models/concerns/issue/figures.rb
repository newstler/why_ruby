# The numbers and rankings of an issue, and who of them may still be shown.
module Issue::Figures
  extend ActiveSupport::Concern

  # The community front page's rankings worth looking back on.
  PEOPLE_RANKINGS = %w[most_trending creators top contributions].freeze
  PROJECT_SORTS = %w[most_trending stars contributors].freeze
  SHOWN = 5
  # More than are shown, so that removing one brings up the next.
  KEPT = 10

  PersonRow = Data.define(:user, :value, :weekly)
  ProjectRow = Data.define(:key, :name, :owner, :url, :value, :members, :weekly)

  class_methods do
    def compute_figures(period)
      times = period.first.beginning_of_day..period.last.end_of_day
      pull_requests = shown_pull_requests(times)

      {
        "members" => User.visible.count,
        "joined" => User.visible.where(created_at: times).count,
        "merged_prs" => pull_requests.values.sum,
        "repositories" => pull_requests.keys.map(&:last).uniq.size,
        "stars_gained" => stars_gained(period),
        "testimonials" => Testimonial.where(published: true, created_at: times, user: User.visible).count,
        "people" => PEOPLE_RANKINGS.to_h { |ranking| [ ranking, ranked_people(ranking, period) ] },
        "projects" => PROJECT_SORTS.to_h { |sort| [ sort, ranked_projects(sort) ] }
      }
    end

    # Merged pull requests per [user id, repository id], as profiles count them.
    def shown_pull_requests(times)
      names = User.visible.pluck(:id, :username).to_h
      repositories = ContributedRepository.countable.index_by(&:id)
      hidden = HiddenContribution.pluck(:user_id, :contributed_repository_id).to_set

      MergedPullRequest.where(user_id: names.keys, contributed_repository_id: repositories.keys, merged_at: times)
        .group(:user_id, :contributed_repository_id).count
        .reject { |(user_id, id), _| hidden.include?([ user_id, id ]) || repositories[id].owner_login.casecmp?(names[user_id].to_s) }
    end

    private

    # What members' own projects gained between their first and last record of the period.
    def stars_gained(period)
      StarSnapshot.joins(:project).merge(Project.visible)
        .where(projects: { user_id: User.visible.select(:id) }, recorded_on: period)
        .order(:recorded_on).pluck(:project_id, :stars).group_by(&:first)
        .sum { |_, rows| [ rows.last.last - rows.first.last, 0 ].max }
    end

    def ranked_people(ranking, period)
      users = User.visible.ranked_by(ranking).limit(KEPT).reject { _1.ranking_value(ranking).zero? }
      first_day = [ StarSnapshot.minimum(:recorded_on), period.first ].compact.max
      trends = first_day <= Date.current ? User.daily_stars_earned(users, first_day:) : {}

      users.map do |user|
        trend = trends[user.id]
        daily = trend ? trend.own.zip(trend.contributed).map(&:sum).first((period.last - first_day).to_i + 1) : []

        { "id" => user.id, "value" => user.ranking_value(ranking), "weekly" => daily.each_slice(7).map { _1.sum.round } }
      end
    end

    def ranked_projects(sort)
      CommunityProject.page(sort:, per: KEPT).filter_map do |project|
        value = project.ranking_value(sort)
        next if value.to_i.zero?

        { "key" => project.key, "name" => project.name, "owner" => project.owner, "url" => project.url,
          "value" => value, "members" => project.members.map(&:id), "weekly" => weekly_gains(project.history) }
      end
    end

    def weekly_gains(history)
      totals = history.to_a.group_by { |date, _| date.beginning_of_week }.values.map { _1.last.last }

      totals.each_cons(2).map { |before, after| [ after - before, 0 ].max }
    end
  end

  # For when the numbers were taken too early. Prose still as written follows them;
  # edited prose stays.
  def recompute!
    before = self.class.default_sections(figures)
    self.figures = self.class.compute_figures(period_start..period_end)
    after = self.class.default_sections(figures)

    update_prose!(after.select { |key, _| sections[key] == before[key] })
  end

  # Leaves out whoever has since gone private, and whatever was removed by hand.
  def people_rows(ranking, limit: SHOWN)
    rows = figures.dig("people", ranking).to_a.reject { excluded.include?("user:#{_1['id']}") }
    users = User.visible.where(id: rows.map { _1["id"] }).index_by(&:id)

    rows.filter_map { |row| PersonRow.new(user: users[row["id"]], value: row["value"], weekly: row["weekly"]) if users[row["id"]] }
      .first(limit)
  end

  # Likewise for projects: hidden, archived and removed ones drop out.
  def project_rows(sort, limit: SHOWN)
    listed = CommunityProject.keys(people: User.visible).to_set
    rows = figures.dig("projects", sort).to_a.select { listed.include?(_1["key"]) && !excluded.include?("project:#{_1['key']}") }
    users = User.visible.where(id: rows.flat_map { _1["members"] }).index_by(&:id)

    rows.filter_map do |row|
      members = row["members"].filter_map { users[_1] }
      next if members.empty?

      ProjectRow.new(**row.slice("key", "name", "owner", "url", "value", "weekly").symbolize_keys, members:)
    end.first(limit)
  end

  def exclude!(entry) = update!(excluded: excluded | [ entry ])

  def restore!(entry) = update!(excluded: excluded - [ entry ])
end
