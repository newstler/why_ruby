module Madmin
  class IssuesController < Madmin::ApplicationController
    # The issue is signed by the person who runs the site.
    AUTHOR = "newstler"

    before_action :set_issue, except: [ :index, :create ]

    def index
      @issues = Issue.includes(:post).order(period_start: :desc)
    end

    def create
      author = User.find_by(username: AUTHOR) || User.admins.first
      return redirect_to main_app.madmin_issues_path, alert: t("controllers.madmin.issues.no_author") unless author

      redirect_to main_app.madmin_issue_path(Issue.build_recap!(author:))
    end

    def show
    end

    def update
      @issue.update_prose!(params.expect(issue: { sections: Issue::Drafting::PROSE }).fetch(:sections))
      done :saved
    end

    def draft
      @issue.draft_prose!
      done :drafted
    end

    def recompute
      return redirect_to main_app.madmin_issue_path(@issue), alert: t("controllers.madmin.issues.already_sent") if @issue.sent_at

      @issue.recompute!
      done :recomputed
    end

    def publish
      @issue.post.update!(published: true)
      done :published
    end

    def test_email
      to = current_admin.email
      as = User.find_by(email: to) || @issue.post.user

      if ResendClient.enabled?
        @issue.send_test_broadcast!(to:, as:)
      else
        @issue.test_email(to:, as:).deliver_now
      end
      done :tested, email: to
    rescue ResendClient::Error, Issue::Error, Net::SMTPError => e
      redirect_to main_app.madmin_issue_path(@issue), alert: e.message
    end

    def deliver
      problem = if !@issue.post.published? then :publish_first
      elsif @issue.sent_at then :already_sent
      elsif !ResendClient.enabled? then :resend_off
      end
      return redirect_to main_app.madmin_issue_path(@issue), alert: t("controllers.madmin.issues.#{problem}") if problem

      SendIssueJob.perform_later(@issue)
      done :sending
    end

    # Puts the contacts into Resend without sending, to check the key and the list first.
    def sync
      return redirect_to main_app.madmin_issue_path(@issue), alert: t("controllers.madmin.issues.resend_off") unless ResendClient.enabled?

      SyncIssueContactsJob.perform_later(@issue)
      done :syncing
    end

    def exclude
      @issue.exclude!(params.expect(:entry))
      done :removed
    end

    def restore
      @issue.restore!(params.expect(:entry))
      done :restored
    end

    def email_preview
      mail = @issue.test_email(to: current_admin.email, as: @issue.post.user)
      render html: mail.html_part.decoded.html_safe, layout: false
    end

    private

    def set_issue
      @issue = Issue.find(params[:id])
    end

    def done(notice, **values)
      redirect_to main_app.madmin_issue_path(@issue), notice: t("controllers.madmin.issues.#{notice}", **values)
    end
  end
end
