# The filters of the community front page. They select people; the projects view lists
# what those people work on.
module CommunityFiltering
  extend ActiveSupport::Concern

  private

  # Narrows +people+ by the request's location, company, open to work and map area, and
  # sets what the page header shows about them.
  def filter_people(people)
    if params[:location].present?
      @filter_location = params[:location].strip
      people = people.merge(people_in(@filter_location))
      @filter_geo_bounds = geo_bounds_of(people_in(@filter_location))
    end

    if params[:company].present?
      @filter_company = params[:company].strip
      company_tokens = @filter_company.split(/\s+/)
      if company_tokens.size > 1
        people = people.where(company_tokens.map { "company LIKE ?" }.join(" OR "), *company_tokens.map { |t| "%#{User.sanitize_sql_like(t)}%" })
      else
        people = people.where(company: @filter_company)
      end
    end

    # A filter on people looking for a job says nothing about projects.
    if params[:open_to_work] == "1" && @listing == :people
      people = people.where(open_to_work: true)
      @filter_open_to_work = true
    end

    filter_by_map_area(people)
  end

  # When a city is filtered for, the visible people elsewhere in its country.
  def elsewhere_in_country
    return unless @filter_location&.include?(", ")

    @filter_country_code = @filter_location.split(", ").last
    User.visible.from_country(@filter_country_code).where.not(normalized_location: @filter_location)
  end

  # A country code alone means everyone in that country.
  def people_in(location)
    location.include?(", ") ? User.visible.by_normalized_location(location) : User.visible.from_country(location)
  end

  # The box around +people+, for the map to zoom to.
  def geo_bounds_of(people)
    bounds = people.where.not(latitude: nil, longitude: nil)
      .pick(Arel.sql("MIN(latitude)"), Arel.sql("MAX(latitude)"), Arel.sql("MIN(longitude)"), Arel.sql("MAX(longitude)"))
    return unless bounds&.all?(&:present?)

    { south: bounds[0], north: bounds[1], west: bounds[2], east: bounds[3] }
  end

  def filter_by_map_area(people)
    return people unless params[:south].present? && params[:north].present? && params[:west].present? && params[:east].present?

    south, north = params[:south].to_f, params[:north].to_f
    west, east = params[:west].to_f, params[:east].to_f
    @bounds = { south: south, north: north, west: west, east: east }

    people = people.where(latitude: south..north)
    if west <= east
      people.where(longitude: west..east)
    else
      people.where("longitude >= ? OR longitude <= ?", west, east)
    end
  end
end
