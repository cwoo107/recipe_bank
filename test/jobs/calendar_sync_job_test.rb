require "test_helper"
require "minitest/mock"
require_relative "../support/fake_network"

class CalendarSyncJobTest < ActiveJob::TestCase
  include FakeNetwork
  DENVER = ActiveSupport::TimeZone["America/Denver"]

  setup do
    travel_to Time.utc(2026, 10, 1, 12) # sync window: Jul 1 2026 – Oct 1 2027
    @household = households(:one)
    @household.update!(time_zone: "America/Denver")
    @source = @household.calendar_sources.create!(name: "Family", provider: "google", color: "seafoam",
                                                  user: users(:one), ical_url: "https://calendar.example.com/family.ics")
    clear_enqueued_jobs
  end

  # Runs the real job with the feed body swapped in for the network fetch.
  def sync_with(body)
    Class.new(CalendarSyncJob) do
      define_method(:fetch) { |_url| body.respond_to?(:call) ? body.call : body }
    end.perform_now(@source.id)
    @source.reload
  end

  def events(title) = @source.calendar_events.where(title:).order(:starts_at)

  test "a weekly series that started long ago is expanded into each week in the window" do
    sync_with file_fixture("recurring.ics").read

    standups = events("Standup")
    assert_operator standups.count, :>, 40
    assert standups.all? { |e| e.starts_at.in_time_zone(DENVER).strftime("%a %H:%M") == "Mon 09:00" },
           "9am local every week, before and after daylight saving ends"
    assert_equal DENVER.local(2026, 7, 6, 9), standups.first.starts_at
    assert standups.all? { |e| e.ends_at - e.starts_at == 1.hour }
  end

  test "excluded, moved and cancelled occurrences follow the feed" do
    sync_with file_fixture("recurring.ics").read
    days = ->(title) { events(title).map { |e| e.starts_at.in_time_zone(DENVER).to_date } }

    assert_not_includes days.("Standup"), Date.new(2026, 10, 12), "EXDATE"
    assert_not_includes days.("Standup"), Date.new(2026, 10, 26), "cancelled occurrence"
    assert_not_includes days.("Standup"), Date.new(2026, 10, 19), "moved occurrence replaces the original"

    moved = events("Standup (moved)").sole
    assert_equal DENVER.local(2026, 10, 19, 11), moved.starts_at
    assert_equal "weekly-1::2026-10-19T15:00:00Z", moved.external_uid
  end

  test "all-day occurrences are midnight in the household's zone" do
    sync_with file_fixture("recurring.ics").read

    rent = events("Pay rent")
    assert_equal [ DENVER.local(2026, 10, 1), DENVER.local(2026, 11, 1), DENVER.local(2026, 12, 1) ], rent.map(&:starts_at)
    assert rent.all?(&:all_day?)
    assert_equal DENVER.local(2026, 10, 1).end_of_day.to_i, rent.first.ends_at.to_i
    assert_equal "FREQ=MONTHLY;COUNT=3", rent.first.recurrence_rule
  end

  test "times with no zone are read as the household's local time" do
    sync_with <<~ICS
      BEGIN:VCALENDAR
      VERSION:2.0
      BEGIN:VEVENT
      UID:floating-1
      DTSTART:20261005T180000
      DTEND:20261005T190000
      SUMMARY:Dinner out
      END:VEVENT
      END:VCALENDAR
    ICS

    assert_equal DENVER.local(2026, 10, 5, 18), events("Dinner out").sole.starts_at
  end

  test "events removed from the feed are removed here; events added in the app are kept" do
    manual = @household.calendar_events.create!(calendar_source: @source, user: users(:one), title: "Added here",
                                                starts_at: 2.days.from_now, ends_at: 2.days.from_now + 1.hour)
    sync_with file_fixture("recurring.ics").read
    assert events("Pay rent").any?

    sync_with "BEGIN:VCALENDAR\nVERSION:2.0\nEND:VCALENDAR\n"

    assert_empty events("Pay rent")
    assert_empty events("Standup")
    assert CalendarEvent.exists?(manual.id)
  end

  # A feed whose events are invitations, answered as given ({ email => PARTSTAT }).
  def invitations_feed(*events, calname: nil)
    vevents = events.flat_map { |event| invitation(**event) }
    [ "BEGIN:VCALENDAR", "VERSION:2.0", ("X-WR-CALNAME:#{calname}" if calname), *vevents, "END:VCALENDAR", "" ].compact.join("\r\n")
  end

  def invitation(uid:, summary:, responses: {}, start: "20261005T180000Z", rrule: nil, recurrence_id: nil)
    [ "BEGIN:VEVENT", "UID:#{uid}", ("RECURRENCE-ID:#{recurrence_id}" if recurrence_id),
      "DTSTART:#{start}", "DURATION:PT1H", ("RRULE:#{rrule}" if rrule), "SUMMARY:#{summary}",
      "ORGANIZER;CN=Boss:mailto:boss@example.com",
      *responses.map { |email, partstat| "ATTENDEE;CN=#{email};PARTSTAT=#{partstat}:mailto:#{email}" },
      "END:VEVENT" ].compact
  end

  def google_feed_url(email) = "https://calendar.google.com/calendar/ical/#{ERB::Util.url_encode(email)}/private-abc123/basic.ics"

  test "invitations the calendar's owner declined are left out; other answers are kept" do
    @source.update_columns(ical_url: google_feed_url("dana@example.com"))
    sync_with invitations_feed(
      { uid: "declined",  summary: "Declined",     responses: { "Dana@Example.com" => "DECLINED", "boss@example.com" => "ACCEPTED" } },
      { uid: "accepted",  summary: "Accepted",     responses: { "dana@example.com" => "ACCEPTED" } },
      { uid: "tentative", summary: "Maybe",        responses: { "dana@example.com" => "TENTATIVE" } },
      { uid: "pending",   summary: "Not answered", responses: { "dana@example.com" => "NEEDS-ACTION" } },
      { uid: "others",    summary: "Others said no", responses: { "dana@example.com" => "ACCEPTED", "sam@example.com" => "DECLINED" } },
      { uid: "solo",      summary: "No guests" }
    )

    assert_empty events("Declined")
    %w[Accepted Maybe Not\ answered Others\ said\ no No\ guests].each { |title| assert events(title).exists?, title }
  end

  test "the owner can be named by the calendar's name instead of the link" do
    sync_with invitations_feed({ uid: "declined", summary: "Declined", responses: { "dana@example.com" => "DECLINED" } },
                               calname: "dana@example.com")
    assert_empty events("Declined")
  end

  test "a decline isn't attributed to the owner on a guess" do
    # alice@example.com added this calendar, but the feed doesn't say it's hers.
    sync_with invitations_feed({ uid: "declined", summary: "Alice said no", responses: { "alice@example.com" => "DECLINED" } },
                               calname: "Family")
    assert events("Alice said no").exists?
  end

  test "an invitation synced earlier and declined since is removed on the next sync" do
    @source.update_columns(ical_url: google_feed_url("dana@example.com"))
    sync_with invitations_feed({ uid: "lunch", summary: "Lunch", responses: { "dana@example.com" => "NEEDS-ACTION" } })
    assert events("Lunch").exists?

    sync_with invitations_feed({ uid: "lunch", summary: "Lunch", responses: { "dana@example.com" => "DECLINED" } })
    assert_empty events("Lunch")
  end

  test "a declined occurrence of a recurring invitation is removed; declining the series removes them all" do
    @source.update_columns(ical_url: google_feed_url("dana@example.com"))
    weekly = { uid: "weekly-sync", summary: "Weekly sync", start: "20261005T150000Z", rrule: "FREQ=WEEKLY;COUNT=4" }
    one_declined = weekly.merge(recurrence_id: "20261012T150000Z", start: "20261012T150000Z", rrule: nil,
                                responses: { "dana@example.com" => "DECLINED" })

    sync_with invitations_feed(weekly.merge(responses: { "dana@example.com" => "ACCEPTED" }), one_declined)
    days = events("Weekly sync").map { |e| e.starts_at.in_time_zone(DENVER).to_date }
    assert_equal [ Date.new(2026, 10, 5), Date.new(2026, 10, 19), Date.new(2026, 10, 26) ], days

    sync_with invitations_feed(weekly.merge(responses: { "dana@example.com" => "DECLINED" }))
    assert_empty events("Weekly sync")
  end

  test "a successful sync clears any earlier error" do
    @source.update!(last_sync_error: "old problem")
    sync_with file_fixture("recurring.ics").read

    assert_nil @source.last_sync_error
    assert @source.synced?
    assert_in_delta Time.current, @source.last_synced_at, 1
  end

  test "a feed that can't be fetched records the error instead of looking synced" do
    @source.update_columns(last_synced_at: 1.day.ago, synced: true)
    sync_with -> { raise CalendarSyncJob::FeedError, "The calendar link returned an error (404)." }

    assert_equal "The calendar link returned an error (404).", @source.last_sync_error
    assert_in_delta Time.current, @source.last_sync_attempted_at, 1
    assert_in_delta 1.day.ago, @source.last_synced_at, 1, "last successful sync is unchanged"
  end

  test "a link that isn't a calendar is reported too" do
    sync_with "<html>not a calendar</html>"
    assert_match(/opened a web page, not a calendar/, @source.last_sync_error)
  end

  # Runs the real fetch, with the network answering with `response` (or
  # raising it).
  def sync_with_network(response)
    with_fake_network(response) { CalendarSyncJob.perform_now(@source.id) }
    @source.reload
  end

  test "failed fetches are explained in plain words, with what to do next" do
    {
      http_response(404)              => /no calendar at that link anymore.*Copy a fresh link/,
      http_response(403)              => /wouldn't let us in.*Copy a fresh link/,
      http_response(503)              => /having trouble right now.*try again on the next automatic sync/,
      SocketError.new("getaddrinfo")  => /website in the calendar link couldn't be found/,
      Net::OpenTimeout.new            => /took too long to respond/
    }.each do |response, message|
      sync_with_network(response)
      assert_match message, @source.last_sync_error
      assert_no_match(/OpenTimeout|SocketError|getaddrinfo/, @source.last_sync_error)
    end
  end

  test "a webcal link is fetched over https, following redirects" do
    feed = file_fixture("recurring.ics").read
    @source.update_columns(ical_url: "webcal://calendar.example.com/family.ics")

    with_fake_network(http_response(301, location: "https://cdn.example.com/family.ics"),
                      http_response(200, body: feed)) do |http|
      CalendarSyncJob.perform_now(@source.id)
      assert_equal [ "/family.ics", "/family.ics" ], http.requests.map(&:path)
      assert http.use_ssl
    end

    assert_nil @source.reload.last_sync_error
    assert_operator events("Standup").count, :>, 40
  end

  test "a feed link pointing at an internal address is refused before connecting" do
    @source.update_columns(ical_url: "http://169.254.169.254/latest/meta-data")
    CalendarSyncJob.perform_now(@source.id)
    assert_match(/can't be synced from/, @source.reload.last_sync_error)
  end

  test "a feed link that isn't a web address says so" do
    @source.update!(ical_url: "not a link")
    CalendarSyncJob.perform_now(@source.id)
    assert_match(/isn't a web address/, @source.reload.last_sync_error)
  end

  test "the scheduled sync runs every few hours and queues every linked calendar" do
    assert_equal "0 */3 * * *", YAML.load_file(Rails.root.join("config/schedule.yml")).dig("sync_all_calendars", "cron")

    SyncAllCalendarsJob.perform_now
    assert_enqueued_with(job: CalendarSyncJob, args: [ @source.id ])
  end
end
