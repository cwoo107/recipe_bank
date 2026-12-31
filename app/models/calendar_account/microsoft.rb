# https://learn.microsoft.com/en-us/graph/api/calendar-list-calendarview
class CalendarAccount::Microsoft < CalendarAccount
  EVENTS_URL = "https://graph.microsoft.com/v1.0/me/calendar/calendarView".freeze
  FIELDS     = "id,subject,bodyPreview,location,start,end,isAllDay,isCancelled,showAs,responseStatus,webLink".freeze

  # Ids that stay the same when an event is moved between folders.
  HEADERS = { "Prefer" => 'IdType="ImmutableId"' }.freeze

  private

  def token_url = "https://login.microsoftonline.com/common/oauth2/v2.0/token"

  def client_credentials
    { client_id: ENV["MICROSOFT_CLIENT_ID"], client_secret: ENV["MICROSOFT_CLIENT_SECRET"] }
  end

  def fetch_events(from, to)
    query  = { startDateTime: from.utc.iso8601, endDateTime: to.utc.iso8601, "$top": 500, "$select": FIELDS }
    url    = "#{EVENTS_URL}?#{query.to_query}"
    events = []
    while url
      page = get(url, HEADERS)
      events.concat(page["value"] || [])
      url = page["@odata.nextLink"]
    end
    events
  end

  # nil for the ones that don't belong on the household's calendar.
  def event_attributes(data)
    return if data["isCancelled"] || data.dig("responseStatus", "response") == "declined"

    {
      external_uid: data["id"],
      title:        data["subject"].to_s.strip.presence&.truncate(255) || "(No title)",
      description:  data["bodyPreview"].presence,
      location:     data.dig("location", "displayName").presence,
      url:          data["webLink"],
      status:       data["showAs"] == "tentative" ? "tentative" : "confirmed",
      **times(data)
    }
  end

  # Times come in UTC, without saying so in the value itself.
  def times(data)
    start, finish = data["start"]["dateTime"], data["end"]["dateTime"]
    return all_day_times(start, finish) if data["isAllDay"]

    utc = ActiveSupport::TimeZone["UTC"]
    { starts_at: utc.parse(start), ends_at: utc.parse(finish), all_day: false }
  end
end
