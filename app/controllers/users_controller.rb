class UsersController < ApplicationController
  include CommunityFiltering

  def index
    @users = User.visible

    @sort = User::Ranking::RANKINGS.key?(params[:sort]) ? params[:sort] : User::Ranking::RANKINGS.keys.first

    @listing = :people
    @users = filter_people(@users)
    if (nearby = elsewhere_in_country)
      @other_country_users = nearby.ranked_by(@sort).page(params[:other_page]).per(20)
    end

    @total_users_count = @users.count

    @leaders = @users.ranking_leaders
    @users = @users.ranked_by(@sort).page(params[:page]).per(20)

    @star_trends = User.listed_daily_stars_earned(@users.to_a + @other_country_users.to_a)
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

    @project_listing = User.sorted_projects(@ruby_repos, sort: params[:project_sort], dir: params[:project_dir])
    @ruby_repos = @project_listing.items
    @star_histories = StarSnapshot.histories(@ruby_repos + @hidden_repos)
    @star_trend = User.daily_stars_earned([ @user ]).fetch(@user.id)

    @contribution_listing = User.sorted_contributions(@user.contributions,
      sort: params[:contribution_sort], dir: params[:contribution_dir])
    @contributions = @contribution_listing.items
    owner = user_signed_in? && current_user == @user
    # Hidden ones follow the same order
    @hidden_contributions = owner ? User.sorted_contributions(@user.contributions(hidden: true),
      sort: @contribution_listing.sort, dir: @contribution_listing.dir).items : []
  end
end
