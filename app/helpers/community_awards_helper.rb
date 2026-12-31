# How an award row writes what its leader leads by.
module CommunityAwardsHelper
  def award_value(ranking, value)
    case ranking
    when "trending", "contributions_today" then star_value("+#{number_with_delimiter(value)}")
    when "creators", "top", "stars" then star_value(number_with_delimiter(value))
    when "most_trending" then t("community.awards.days", count: value)
    when "contributions" then t("community.awards.pull_requests", count: value, formatted: number_with_delimiter(value))
    when "contributors" then t("community.awards.people", count: value)
    when "projects" then number_with_delimiter(value)
    when "new", "recent" then l(value, format: "%B %d")
    end
  end

  private

  def star_value(text)
    safe_join([ inline_svg_tag("star.svg", class: "w-3 h-3 text-amber-500"), text ], " ")
  end
end
