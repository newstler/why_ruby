# The ways the community front page orders people. Each one is also an award: whoever it
# puts first leads it. "Top" rankings go by stars, "Most" rankings by count.
module User::Ranking
  extend ActiveSupport::Concern

  # In the order of the award rows, the first one being the default sort.
  RANKINGS = {
    "trending" => "stars_gained + contribution_score_today",
    "most_trending" => "trending_days_count",
    "creators" => "COALESCE(github_stars_sum, 0)",
    "projects" => "COALESCE(github_repos_count, 0)",
    "top" => "contribution_score",
    "contributions" => "contributed_prs_count",
    "contributions_today" => "contribution_score_today",
    "new" => "users.created_at"
  }.freeze

  # The rankings a profile shows a place in, in order. Joining date says nothing about standing,
  # and a place in today's rankings says little: a gain today earns a crown instead.
  STANDINGS = %w[most_trending creators projects top contributions].freeze

  Standing = Data.define(:ranking, :place, :value)

  included do
    # Ties go to the larger total of stars.
    scope :ranked_by, ->(ranking) {
      order(Arel.sql("#{RANKINGS.fetch(ranking)} DESC"),
        Arel.sql("COALESCE(github_stars_sum, 0) + contribution_score DESC"), :id)
    }
  end

  class_methods do
    # Who leads each ranking among these people; nil where nobody has anything to show for it.
    def ranking_leaders
      RANKINGS.keys.to_h do |ranking|
        leader = ranked_by(ranking).first
        [ ranking, (leader if leader && leader.ranking_value(ranking) != 0) ]
      end
    end
  end

  # This person's place among everyone public, in each ranking they have something to show in,
  # best place first. Equal numbers share a place.
  def standings
    return [] unless public?

    STANDINGS.filter_map do |ranking|
      value = ranking_value(ranking)
      next if value.zero?

      ahead = User.visible.where("#{RANKINGS.fetch(ranking)} > ?", value).count
      Standing.new(ranking:, place: ahead + 1, value:)
    end.sort_by.with_index { |standing, order| [ standing.place, order ] }
  end

  # Whether this person leads today's gains among everyone public.
  def trending_today? = total_stars_gained.positive? && User.visible.ranked_by("trending").first == self

  # What the ranking goes by: a number, or for newcomers the day they joined.
  def ranking_value(ranking)
    case ranking
    when "trending" then total_stars_gained
    when "most_trending" then trending_days_count
    when "creators" then total_github_stars
    when "projects" then github_repos_count.to_i
    when "top" then contribution_score
    when "contributions" then contributed_prs_count
    when "contributions_today" then contribution_score_today
    when "new" then created_at.to_date
    end
  end
end
