class Teams::MembersController < ApplicationController
  before_action :authenticate_user!
  before_action :require_team_admin!, only: [ :destroy ]

  def index
    @memberships = current_team.memberships.includes(:user, :invited_by)
  end

  def show
    @membership = current_team.memberships.includes(:user, :invited_by).find(params[:id])
  end

  def destroy
    membership = current_team.memberships.find(params[:id])

    if membership.owner? && current_team.memberships.where(role: "owner").count == 1
      redirect_to team_members_path(current_team), alert: t("controllers.teams.members.cannot_remove_last_owner")
      return
    end

    membership.destroy
    redirect_to team_members_path(current_team), notice: t("controllers.teams.members.destroy.removed", name: membership.user.name)
  end
end
