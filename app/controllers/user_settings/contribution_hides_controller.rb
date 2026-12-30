class UserSettings::ContributionHidesController < ApplicationController
  before_action :authenticate_user!
  before_action :set_repository

  def create
    current_user.hide_contribution!(@repository)
    render_contributions_update
  end

  def destroy
    current_user.unhide_contribution!(@repository)
    render_contributions_update
  end

  private

  # Only repositories the person has merged pull requests in can be hidden.
  def set_repository
    @repository = current_user.merged_pull_requests
      .find_by!(contributed_repository_id: params.expect(:repository_id))
      .contributed_repository
  end

  def render_contributions_update
    listing = User.sorted_contributions(current_user.contributions,
      sort: params[:contribution_sort], dir: params[:contribution_dir])
    contributions = listing.items
    # Hidden ones follow the same order
    hidden_contributions = User.sorted_contributions(current_user.contributions(hidden: true),
      sort: listing.sort, dir: listing.dir).items

    respond_to do |format|
      format.turbo_stream do
        render turbo_stream: [
          turbo_stream.replace("contributions_panel", partial: "users/contributions_panel",
            locals: { contributions:, hidden_contributions:, user: current_user }),
          turbo_stream.update("contributions_count", html: contributions.size.to_s),
          turbo_stream.replace("profile_stars", partial: "users/profile_stars", locals: { user: current_user }),
          turbo_stream.replace_all(".profile-stars-mobile", partial: "users/profile_stars_mobile", locals: { user: current_user }),
          turbo_stream.replace_all(".profile-standings", partial: "users/standings", locals: { user: current_user }),
          turbo_stream.replace_all(".profile-crown", partial: "users/profile_crown", locals: { user: current_user }),
          turbo_stream.replace_all(".profile-trend", partial: "users/profile_trend",
            locals: { trend: User.daily_stars_earned([ current_user ]).fetch(current_user.id) })
        ]
      end
      format.html { redirect_to user_path(current_user) }
    end
  end
end
