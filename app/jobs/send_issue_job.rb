class SendIssueJob < ApplicationJob
  queue_as :default

  discard_on Issue::AlreadySent

  def perform(issue)
    issue.send_broadcast!
  end
end
