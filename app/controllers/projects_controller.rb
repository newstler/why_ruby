# The community front page listing projects in place of people.
class ProjectsController < ApplicationController
  include CommunityFiltering

  def index
    @listing = :projects
    @sort = CommunityProject::SORTS.include?(params[:sort]) ? params[:sort] : CommunityProject::SORTS.first

    people = filter_people(User.visible)
    @projects = CommunityProject.page(people:, sort: @sort, page: params[:page])
    @leaders = CommunityProject.leaders(people:) unless request.format.turbo_stream? # further pages show no awards
    @total_count = @projects.total_count

    if (nearby = elsewhere_in_country)
      @other_country_projects = CommunityProject.page(people: nearby, except: CommunityProject.keys(people:),
        sort: @sort, page: params[:other_page])
    end
  end
end
