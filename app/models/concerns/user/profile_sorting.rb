# How the lists on a profile are ordered. Trending leads the choices, and so is the default,
# only while something on the list gained today.
module User::ProfileSorting
  extend ActiveSupport::Concern

  # +keys+ are the sorts on offer, the first being the default; +dir+ is "asc" or "desc".
  Listing = Data.define(:items, :keys, :sort, :dir)

  PROJECT_SORTS = {
    "trending" => ->(project) { [ -project.stars_gained, -project.stars ] },
    "fresh" => nil, # as they arrive
    "stars" => ->(project) { -project.stars },
    "az" => ->(project) { project.name.downcase }
  }.freeze

  CONTRIBUTION_SORTS = {
    "trending" => ->(contribution) { [ -contribution.gained, -contribution.points ] },
    "stars" => nil, # as they arrive: most earned stars first
    "recent" => ->(contribution) { -contribution.last_merged_at.to_f },
    "prs" => ->(contribution) { -contribution.merged_count },
    "repo_stars" => ->(contribution) { -contribution.repository.stars },
    "az" => ->(contribution) { contribution.repository.name_with_owner.downcase }
  }.freeze

  class_methods do
    def sorted_projects(projects, sort: nil, dir: nil)
      sorted_listing(projects, PROJECT_SORTS, trending: projects.any? { |p| p.stars_gained.positive? }, sort:, dir:)
    end

    def sorted_contributions(contributions, sort: nil, dir: nil)
      sorted_listing(contributions, CONTRIBUTION_SORTS, trending: contributions.any? { |c| c.gained.positive? }, sort:, dir:)
    end

    private

    def sorted_listing(items, sorts, trending:, sort:, dir:)
      keys = trending ? sorts.keys : sorts.keys - [ "trending" ]
      sort = keys.first unless keys.include?(sort)
      dir = dir == "asc" ? "asc" : "desc"

      sorted = sorts[sort] ? items.sort_by(&sorts[sort]) : items.to_a
      # A to Z reads ascending, everything else descending
      sorted = sorted.reverse unless dir == (sort == "az" ? "asc" : "desc")

      Listing.new(items: sorted, keys:, sort:, dir:)
    end
  end
end
