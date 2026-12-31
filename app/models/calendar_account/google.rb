# https://developers.google.com/workspace/calendar/api/v3/reference/events/list
class CalendarAccount::Google < CalendarAccount
  EVENTS_URL = "https://www.googleapis.com/calendar/v3/calendars/primary/events".freeze

  private

  def token_url = "https://oauth2.googleapis.com/token"

  def client_credentials
    { client_id: ENV["GOOGLE_CLIENT_ID"], client_secret: ENV["GOOGLE_CLIENT_SECRET"] }
  end

  def fetch_events(from, to)
    query  = { singleEvents: true, timeMin: from.utc.iso8601, timeMax: to.utc.iso8601, maxResults: 2500 }
    events = []
    loop do
      page = get("#{EVENTS_URL}?#{query.to_query}")
      events.concat(page["items"] || [])
      return events if page["nextPageToken"].blank?

      query[:pageToken] = page["nextPageToken"]
    end
  end

  # nil for the ones that don't belong on the household's calendar.
  def event_attributes(data)
    return if data["status"] == "cancelled" || data["eventType"] == "workingLocation" || declined?(data)

    {
      external_uid: data["id"],
      title:        data["summary"].to_s.strip.presence&.truncate(255) || "(No title)",
      description:  data["description"].presence,
      location:     data["location"].presence,
      url:          data["htmlLink"],
      status:       data["status"] == "tentative" ? "tentative" : "confirmed",
      **times(data["start"], data["end"])
    }
  end

  def times(start, finish)
    return all_day_times(start["date"], finish["date"]) if start["date"]

    { starts_at: Time.iso8601(start["dateTime"]), ends_at: Time.iso8601(finish["dateTime"]), all_day: false }
  end

  def declined?(data)
    Array(data["attendees"]).any? { |attendee| attendee["self"] && attendee["responseStatus"] == "declined" }
  end

  # Google also answers 403 when we've asked too often, or when the Calendar
  # API is off for our project — signing in again wouldn't help with those.
  def permission_denied?(status, body)
    status == 403 && body.match?(/insufficientPermissions|ACCESS_TOKEN_SCOPE_INSUFFICIENT/)
  end
end
