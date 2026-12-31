# The few calls we make to Resend's REST API.
class ResendClient
  URL = "https://api.resend.com"
  # Resend allows ten requests a second for the whole account.
  PAUSE = 0.12
  RETRIES = 5

  class Error < StandardError
    attr_reader :status

    def initialize(message, status: nil)
      super(message)
      @status = status
    end
  end

  # The development database holds real members, so only production talks to Resend.
  def self.enabled? = (Rails.env.production? || Rails.env.test?) && Setting.get(:resend_api_key).present?

  def self.from = Setting.get(:resend_from, default: "Ruby Community <news@rubycommunity.org>")

  def self.contact_path(email) = "/contacts/#{ERB::Util.url_encode(email)}"

  def get(path, query = {}) = request(Net::HTTP::Get, query.empty? ? path : "#{path}?#{query.to_query}")
  def post(path, body = {}) = request(Net::HTTP::Post, path, body)
  def patch(path, body) = request(Net::HTTP::Patch, path, body)
  def delete(path) = request(Net::HTTP::Delete, path)

  # Every page of a listing.
  def list(path, query = {})
    items = []
    loop do
      page = get(path, query.merge(limit: 100, after: items.last&.fetch("id")).compact)
      items.concat(page.fetch("data", []))
      break items unless page["has_more"] && page["data"].present?
    end
  end

  private

  def request(verb, path, body = nil)
    raise Error, "Resend is only used in production, with an API key set" unless self.class.enabled?

    uri = URI("#{URL}#{path}")
    message = verb.new(uri, "Authorization" => "Bearer #{Setting.get(:resend_api_key)}", "Content-Type" => "application/json")
    message.body = body.to_json if body

    response = perform(uri, message)
    parsed = response.body.present? ? JSON.parse(response.body) : {}
    return parsed if response.is_a?(Net::HTTPSuccess)

    raise Error.new("Resend #{response.code} on #{message.method}: #{parsed['message']}", status: response.code.to_i)
  rescue JSON::ParserError
    raise Error, "Resend answered with something unreadable"
  end

  def perform(uri, message)
    RETRIES.times do |attempt|
      sleep(PAUSE) unless Rails.env.test?
      response = Net::HTTP.start(uri.host, uri.port, use_ssl: true) { _1.request(message) }
      return response unless response.code == "429" && attempt < RETRIES - 1

      sleep(1) unless Rails.env.test?
    end
  end
end
