class UpdateContributionsJob < ApplicationJob
  queue_as :default

  def perform(user_id = nil)
    result = User.update_contributions!(user_id)

    Rails.logger.info "Contributions updated: #{result[:updated]}, failed: #{result[:failed]}"
    Rails.logger.warn "Contribution errors: #{result[:errors].first(10).join(', ')}" if result[:errors].any?
  end
end
