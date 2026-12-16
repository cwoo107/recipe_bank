require "json"
require "mail"
require "mail/smtp_envelope"
require "net/http"

# Action Mailer delivery method for Cloudflare Email Sending, registered as
# :cloudflare in config/initializers/cloudflare_email.rb. Posts the finished
# MIME message to Cloudflare's HTTPS API rather than its SMTP relay, because
# Railway blocks outbound SMTP below its Pro plan.
# https://developers.cloudflare.com/api/resources/email_sending/methods/send_raw/
class CloudflareDelivery
  # Cloudflare didn't accept the message.
  class Error < StandardError; end

  API_HOST = "api.cloudflare.com".freeze

  # The address bounced or reported us as spam before, so Cloudflare won't
  # send to it.
  RECIPIENT_SUPPRESSED = 10205

  attr_accessor :settings

  def initialize(settings)
    @settings = { open_timeout: 5, read_timeout: 15 }.merge(settings)
  end

  # Raises when the message wasn't accepted, except for a suppressed
  # recipient: trying again can't help, and one dead address shouldn't stop
  # whatever was sending (TrialRemindersJob emails many households in a run).
  def deliver!(mail)
    response = post(Mail::SmtpEnvelope.new(mail))
    body     = parse(response)

    if response.is_a?(Net::HTTPSuccess) && body["success"]
      log_undelivered(body["result"])
    elsif error_codes(body).include?(RECIPIENT_SUPPRESSED)
      Rails.logger.warn("Cloudflare didn't send #{mail.message_id}: address is on the suppression list")
    else
      raise Error, "Cloudflare refused the email (HTTP #{response.code}): #{error_summary(body)}"
    end
  end

  private

  def post(envelope)
    request = Net::HTTP::Post.new("/client/v4/accounts/#{settings.fetch(:account_id)}/email/sending/send_raw")
    request["Authorization"] = "Bearer #{settings.fetch(:api_token)}"
    request["Content-Type"]  = "application/json"
    request.body = { from: envelope.from, recipients: envelope.to, mime_message: envelope.message }.to_json

    Net::HTTP.start(API_HOST, 443, use_ssl: true, open_timeout: settings[:open_timeout],
                                   read_timeout: settings[:read_timeout]) { |http| http.request(request) }
  end

  # An outage can answer with an HTML error page instead of JSON.
  def parse(response)
    body = JSON.parse(response.body.to_s)
    body.is_a?(Hash) ? body : {}
  rescue JSON::ParserError
    {}
  end

  def error_codes(body) = Array(body["errors"]).map { |error| error["code"] }

  def error_summary(body)
    Array(body["errors"]).map { |error| "#{error["message"]} (#{error["code"]})" }.join(", ").presence || "no details given"
  end

  # Counts only: the logs don't need people's addresses.
  def log_undelivered(result)
    %w[permanent_bounces suppressed_recipients].each do |outcome|
      count = Array(result&.dig(outcome)).size
      Rails.logger.warn("Cloudflare #{result["message_id"]}: #{count} #{outcome.humanize(capitalize: false)}") if count.positive?
    end
  end
end
