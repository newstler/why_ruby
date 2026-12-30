class UsersController < ApplicationController
  include CommunityFiltering

  def index
    @users = User.visible

    # Sorting - set up early so it can be applied to both main and other country users
    @sort = params[:sort].presence || "trending"
    @dir  = params[:dir] == "asc" ? "asc" : "desc"

    # Normalize legacy/alternate sort params to our toggle model
    case @sort
    when "old"
      @sort = "new"
      @dir = "asc"
    when "za", "z-a"
      @sort = "az"
      @dir = "desc"
    end

    @listing = :people
    @users = filter_people(@users)
    if (nearby = elsewhere_in_country)
      @other_country_users = apply_sorting(nearby).page(params[:other_page]).per(20)
    end

    @total_users_count = @users.count

    @users = apply_sorting(@users)
    @users = @users.page(params[:page]).per(20)

    @star_trends = User.daily_stars_earned(@users.to_a + @other_country_users.to_a)
  end

  def show
    @user = User.friendly.find(params[:id])

    # Handle non-public profiles (only owner can view)
    unless @user.public? || (user_signed_in? && current_user == @user)
      redirect_to helpers.community_index_path, alert: "This profile is private."
      return
    end

    # Load posts with pagination support
    # Show unpublished posts only to the owner
    @posts = if user_signed_in? && current_user == @user
               @user.posts.includes(:category, :tags)
                          .page(params[:page])
    else
               @user.posts.published.includes(:category, :tags)
                          .page(params[:page])
    end

    # Load all comments for display in the comments tab
    @comments = @user.comments.published.includes(:post)
                     .order(created_at: :desc)
                     .page(params[:page])

    # Keep recent comments for backward compatibility if needed
    @recent_comments = @user.comments.published.includes(:post)
                            .order(created_at: :desc)
                            .limit(9)

    # Get Ruby repositories for projects tab
    # Owner sees visible + hidden repos, others only see visible
    if user_signed_in? && current_user == @user
      @ruby_repos = @user.visible_ruby_repositories
      @hidden_repos = @user.hidden_ruby_repositories
    else
      @ruby_repos = @user.visible_ruby_repositories
      @hidden_repos = []
    end

    # Sort projects
    @project_sort = params[:project_sort].presence || "fresh"
    @project_dir = params[:project_dir] == "asc" ? "asc" : "desc"
    @ruby_repos = sort_projects(@ruby_repos)
    @star_histories = StarSnapshot.histories(@ruby_repos + @hidden_repos)
    @star_trend = User.daily_stars_earned([ @user ]).fetch(@user.id)

    @contribution_sort = params[:contribution_sort].presence || "stars"
    @contribution_dir = params[:contribution_dir] == "asc" ? "asc" : "desc"
    @contributions = sort_contributions(@user.contributions)
    owner = user_signed_in? && current_user == @user
    @hidden_contributions = owner ? sort_contributions(@user.contributions(hidden: true)) : []
  end

  private

  def sort_projects(repos)
    ascending = @project_dir == "asc"
    sorted = case @project_sort
    when "trending"
      repos.sort_by { |r| [ -r.stars_gained, -r.stars ] }
    when "stars"
      repos.sort_by { |r| -r.stars }
    when "az"
      repos.sort_by { |r| r.name.downcase }
    else # "fresh"
      repos
    end
    # az defaults to asc, others default to desc — reverse when opposite
    if @project_sort == "az"
      ascending ? sorted : sorted.reverse
    else
      ascending ? sorted.reverse : sorted
    end
  end

  # Contributions arrive with the most earned stars first.
  def sort_contributions(contributions)
    sorted = case @contribution_sort
    when "recent"
      contributions.sort_by { |c| -c.last_merged_at.to_f }
    when "prs"
      contributions.sort_by { |c| -c.merged_count }
    when "repo_stars"
      contributions.sort_by { |c| -c.repository.stars }
    when "az"
      contributions.sort_by { |c| c.repository.name_with_owner.downcase }
    else
      contributions
    end
    # az reads ascending, the others descending
    natural_dir = @contribution_sort == "az" ? "asc" : "desc"
    @contribution_dir == natural_dir ? sorted : sorted.reverse
  end

  def apply_sorting(scope)
    direction = @dir.to_sym

    case @sort
    when "trending"
      # Today's stars plus today's contribution points; ties go to the all-time totals.
      sql_direction = direction == :asc ? "ASC" : "DESC"
      scope.order(Arel.sql("stars_gained + contribution_score_today #{sql_direction}"), total_stars_order(direction))
    when "most_trending"
      # Days spent first in "Trending today".
      scope.order(trending_days_count: direction).order(total_stars_order(direction))
    when "creators"
      # Stars on their own projects alone.
      sql_direction = direction == :asc ? "ASC" : "DESC"
      scope.order(Arel.sql("COALESCE(github_stars_sum, 0) #{sql_direction}"), total_stars_order(direction))
    when "contributions"
      scope.order(contribution_score: direction, github_stars_sum: direction)
    when "contributions_today"
      scope.order(contribution_score_today: direction, contribution_score: direction)
    when "new"
      scope.order(created_at: direction)
    when "old"
      scope.order(created_at: direction)
    when "projects"
      # How many projects of their own, as their cards show.
      sql_direction = direction == :asc ? "ASC" : "DESC"
      scope.order(Arel.sql("COALESCE(github_repos_count, 0) #{sql_direction}"), total_stars_order(direction))
    when "az"
      scope.order(Arel.sql("COALESCE(name, username) #{direction == :asc ? 'ASC' : 'DESC'}"))
    else
      scope.order(total_stars_order(direction), published_posts_count: direction, github_repos_count: direction)
    end
  end

  # Personal and contributed stars together, as the cards show them.
  def total_stars_order(direction)
    sql_direction = direction == :asc ? "ASC" : "DESC"
    Arel.sql("COALESCE(github_stars_sum, 0) + contribution_score #{sql_direction}")
  end
end
