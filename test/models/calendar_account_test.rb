require "test_helper"
require_relative "../support/fake_network"

# Syncing calendars connected by signing in, through CalendarSyncJob, with
# the providers' answers faked.
class CalendarAccountTest < ActiveJob::TestCase
  include FakeNetwork
  DENVER = ActiveSupport::TimeZone["America/Denver"]

  setup do
    travel_to Time.utc(2026, 10, 1, 12)
    @household = households(:one)
    @household.update!(time_zone: "America/Denver")
  end

  def source_for(provider, **attributes)
    @source = @household.calendar_sources.create!(
      user: users(:one), name: "Mine", provider:, color: "honey", external_id: "acct-1", refresh_token: "refresh-1",
      access_token: "access-1", token_expires_at: 1.hour.from_now, **attributes
    )
  end

  def json(code, body) = http_response(code, body: body.to_json)

  def sync(*responses)
    with_fake_network(*responses) do |http|
      CalendarSyncJob.perform_now(@source.id)
      @source.reload
      return http.requests
    end
  end

  def event(title) = @source.calendar_events.find_by!(title:)

  test "Google events, over several pages, leaving out declined and cancelled ones" do
    source_for "google"
    timed = { start: { dateTime: "2026-10-05T18:00:00-06:00" }, end: { dateTime: "2026-10-05T19:00:00-06:00" } }
    requests = sync(
      json(200, items: [
        { id: "a", status: "confirmed", summary: "Dinner", location: "Home", htmlLink: "https://calendar.google.com/a", **timed },
        { id: "b", status: "cancelled" },
        { id: "c", summary: "Not going", attendees: [ { self: true, responseStatus: "declined" } ], **timed },
        { id: "d", summary: "Office", eventType: "workingLocation", **timed }
      ], nextPageToken: "p2"),
      json(200, items: [ { id: "e", status: "tentative", summary: "Trip", start: { date: "2026-10-09" }, end: { date: "2026-10-12" } } ])
    )

    assert_nil @source.last_sync_error
    assert_equal %w[a e], @source.calendar_events.pluck(:external_uid).sort
    assert_equal DENVER.local(2026, 10, 5, 18), event("Dinner").starts_at
    trip = event("Trip")
    assert trip.all_day?
    assert_equal "tentative", trip.status
    assert_equal [ DENVER.local(2026, 10, 9), DENVER.local(2026, 10, 11, 23, 59, 59) ], [ trip.starts_at, trip.ends_at ]
    assert_equal "Bearer access-1", requests.first["Authorization"]
    assert_includes requests.last.path, "pageToken=p2"

    sync json(200, items: [])
    assert_empty @source.calendar_events, "events deleted in Google are removed here"
  end

  test "Microsoft events are read as UTC, and a used-up token is replaced" do
    source_for "outlook", token_expires_at: 1.minute.ago
    requests = sync(
      json(200, access_token: "access-2", expires_in: 3600, refresh_token: "refresh-2"),
      json(200, value: [
        { id: "a", subject: "Dentist", isAllDay: false, showAs: "busy", location: { displayName: "Main St" },
          start: { dateTime: "2026-10-05T15:00:00.0000000", timeZone: "UTC" }, end: { dateTime: "2026-10-05T16:00:00.0000000", timeZone: "UTC" } },
        { id: "b", subject: "Declined", responseStatus: { response: "declined" },
          start: { dateTime: "2026-10-05T15:00:00.0000000" }, end: { dateTime: "2026-10-05T16:00:00.0000000" } }
      ], "@odata.nextLink": "https://graph.microsoft.com/v1.0/next?page=2"),
      json(200, value: [
        { id: "c", subject: "Holiday", isAllDay: true, start: { dateTime: "2026-10-12T00:00:00.0000000" }, end: { dateTime: "2026-10-13T00:00:00.0000000" } }
      ])
    )

    assert_equal %w[access-2 refresh-2], [ @source.access_token, @source.refresh_token ]
    assert_includes requests.first.body, "refresh_token=refresh-1"
    assert_equal [ "Bearer access-2", "/v1.0/next?page=2" ], [ requests.last["Authorization"], requests.last.path ]
    assert_equal %w[a c], @source.calendar_events.pluck(:external_uid).sort
    assert_equal Time.utc(2026, 10, 5, 15), event("Dentist").starts_at
    assert_equal DENVER.local(2026, 10, 12), event("Holiday").starts_at
  end

  test "when permission is gone they're asked to sign in again, and keep their events" do
    source_for "google", token_expires_at: 1.minute.ago
    kept = @source.calendar_events.create!(user: users(:one), household: @household, external_uid: "a", title: "Kept",
                                           starts_at: 1.day.from_now, ends_at: 2.days.from_now)
    sync json(400, error: "invalid_grant")

    assert_equal CalendarAccount::SIGN_IN_AGAIN, @source.last_sync_error
    assert CalendarEvent.exists?(kept.id)
  end

  test "trouble at the provider is reported as temporary" do
    source_for "google"
    [ json(503, {}), Timeout::Error.new, json(403, error: { errors: [ { reason: "rateLimitExceeded" } ] }) ].each do |response|
      sync response
      assert_equal CalendarAccount::TEMPORARY, @source.last_sync_error
    end
  end
end
