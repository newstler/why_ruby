class MagazineController < ApplicationController
  def show
    @post = Post.includes(:user, :category).friendly.find(params[:id])
    @issue = @post.issue
    return head :not_found unless @issue && readable?
    # Issues are read and shared on the community domain.
    if Rails.env.production? && params[:preview].blank? && request.host == Rails.application.config.x.domains.primary
      return redirect_to helpers.magazine_canonical_url(@post), status: :moved_permanently, allow_other_host: true
    end

    @comments = @post.comments.published.includes(:user).order(created_at: :asc)
  end

  private

  # A draft opens for its author, an admin, or whoever has the preview link from the admin panel.
  def readable?
    @post.published? || @issue.previewable_with?(params[:preview]) ||
      (user_signed_in? && (current_user == @post.user || current_user.admin?))
  end
end
