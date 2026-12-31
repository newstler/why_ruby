class SyncNewsPreferenceJob < ApplicationJob
  queue_as :default

  retry_on ResendClient::Error, wait: :polynomially_longer, attempts: 5

  def perform(user)
    user.sync_news_preference!
  end
end
