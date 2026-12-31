class SyncIssueContactsJob < ApplicationJob
  queue_as :default

  def perform(issue)
    issue.check_contacts!
  end
end
