# The community front page listing projects in place of people.
class ProjectsController < ApplicationController
  include CommunityFiltering

  def index
    @listing = :projects
    @sort = CommunityProject::SORTS.include?(params[:sort]) ? params[:sort] : CommunityProject::SORTS.first
    @dir = params[:dir] == "asc" ? "asc" : "desc"

    people = filter_people(User.visible)
    @projects = CommunityProject.page(people:, sort: @sort, dir: @dir, page: params[:page])
    @total_count = @projects.total_count

    if (nearby = elsewhere_in_country)
      @other_country_projects = CommunityProject.page(people: nearby, except: CommunityProject.keys(people:),
        sort: @sort, dir: @dir, page: params[:other_page])
    end
  end
end
