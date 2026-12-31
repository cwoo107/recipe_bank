require "net/http"

# The Google or Microsoft account behind a calendar that was connected by
# signing in (CalendarSource#signed_in?). Reads the account's main calendar
# through the provider's API and brings the source's events in line with it.
#
# Subclasses know one provider's API: where its tokens and events live, and
# how to read an event. Both APIs expand recurring events themselves, each
# occurrence with its own id.
class CalendarAccount
  # Messages are shown to the household, so they say what to do about it.
  class Error < StandardError; end

  SIGN_IN_AGAIN = "We no longer have permission to read this calendar. Open its settings and sign in again to reconnect it.".freeze
  TEMPORARY     = "The calendar's provider couldn't be reached or is having trouble. " \
                  "This is usually temporary — it'll try again on the next automatic sync, every few hours.".freeze

  # Token endpoint errors that mean the person has to sign in again.
  SIGN_IN_ERRORS = %w[invalid_grant interaction_required consent_required login_required].freeze

  NETWORK_ERRORS = [ SocketError, SystemCallError, Timeout::Error, OpenSSL::SSL::SSLError, IOError, Net::ProtocolError ].freeze

  def self.for(source)
    { "google" => Google, "outlook" => Microsoft }.fetch(source.provider).new(source)
  end

  def initialize(source)
    @source = source
  end

  def sync(from:, to:)
    # Read everything before changing anything, so a failure part-way
    # through the pages doesn't look like deleted events.
    events = fetch_events(from, to).filter_map { |data| event_attributes(data) }
    events.each { |attributes| save_event(attributes) }
    @source.remove_events_missing_from(events.pluck(:external_uid), since: from)
  end

  private

  attr_reader :source

  def save_event(attributes)
    event = source.calendar_events.find_or_initialize_by(external_uid: attributes[:external_uid])
    event.update!(user_id: source.user_id, household_id: source.household_id, **attributes)
  rescue ActiveRecord::RecordInvalid => e
    Rails.logger.warn "[CalendarAccount] Skipping an event of source=#{source.id}: #{e.message}"
  end

  # All-day events: midnight in the household's zone to the last second of
  # the final day (providers give the day after).
  def all_day_times(first_day, day_after)
    starts_at = Date.iso8601(first_day.first(10)).in_time_zone
    ends_at   = Date.iso8601(day_after.first(10)).in_time_zone - 1.second
    { starts_at:, ends_at: [ ends_at, starts_at.end_of_day ].max, all_day: true }
  end

  def get(url, headers = {})
    uri = URI(url)
    status, body = request(uri, Net::HTTP::Get.new(uri, { "Authorization" => "Bearer #{access_token}", **headers }))
    return JSON.parse(body) if status == 200

    # The provider's reason is for us; it can point at our own setup.
    Rails.logger.warn "[CalendarAccount] source=#{source.id} HTTP #{status}: #{body.truncate(500)}"
    raise Error, status == 401 || permission_denied?(status, body) ? SIGN_IN_AGAIN : TEMPORARY
  end

  def permission_denied?(status, _body) = status == 403

  def access_token
    refresh_access_token unless source.access_token.present? && source.token_expires_at&.after?(1.minute.from_now)
    source.access_token
  end

  def refresh_access_token
    uri  = URI(token_url)
    post = Net::HTTP::Post.new(uri)
    post.set_form_data(grant_type: "refresh_token", refresh_token: source.refresh_token, **client_credentials)
    status, body = request(uri, post)
    tokens = JSON.parse(body)

    unless status == 200
      Rails.logger.warn "[CalendarAccount] source=#{source.id} token refresh HTTP #{status}: #{tokens["error"]}"
      raise Error, SIGN_IN_ERRORS.include?(tokens["error"]) ? SIGN_IN_AGAIN : TEMPORARY
    end

    source.update!(access_token: tokens.fetch("access_token"),
                   token_expires_at: tokens.fetch("expires_in").to_i.seconds.from_now,
                   # Microsoft sends a new one each time, to use from then on.
                   refresh_token: tokens["refresh_token"].presence || source.refresh_token)
  rescue JSON::ParserError
    raise Error, TEMPORARY
  end

  def request(uri, request)
    http = Net::HTTP.new(uri.host, uri.port)
    http.use_ssl = true
    http.open_timeout = 10
    http.read_timeout = 20

    status, body = nil, +""
    http.start do
      http.request(request) do |response|
        status = response.code.to_i
        response.read_body { |chunk| body << chunk }
      end
    end
    [ status, body.force_encoding(Encoding::UTF_8) ]
  rescue *NETWORK_ERRORS => e
    Rails.logger.warn "[CalendarAccount] source=#{source.id} #{e.class}: #{e.message}"
    raise Error, TEMPORARY
  end
end
