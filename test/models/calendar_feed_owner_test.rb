require "test_helper"

class CalendarFeedOwnerTest < ActiveSupport::TestCase
  def calendar(calname: nil, attendee: nil)
    Icalendar::Calendar.parse(<<~ICS).first
      BEGIN:VCALENDAR
      VERSION:2.0
      #{"X-WR-CALNAME:#{calname}" if calname}
      BEGIN:VEVENT
      UID:1
      DTSTART:20261005T180000Z
      #{"ATTENDEE;PARTSTAT=DECLINED:mailto:#{attendee}" if attendee}
      END:VEVENT
      END:VCALENDAR
    ICS
  end

  def declined?(url, **options)
    cal = calendar(**options)
    CalendarFeedOwner.new(url, cal).declined?(cal.events.first)
  end

  test "reads the address out of a Google secret iCal link, plus signs and all" do
    url = "https://calendar.google.com/calendar/ical/dana%2Bhome%40gmail.com/private-abc/basic.ics"
    assert declined?(url, attendee: "dana+home@gmail.com")
    assert_not declined?(url, attendee: "dana@gmail.com")
  end

  test "a calendar name only counts when it's an email address" do
    assert declined?("webcal://p01-caldav.icloud.com/published/2/abc", calname: "dana@icloud.com", attendee: "dana@icloud.com")
    assert_not declined?("webcal://p01-caldav.icloud.com/published/2/abc", calname: "Dana", attendee: "dana@icloud.com")
  end

  test "keeps everything when the feed names no owner or the link can't be read" do
    assert_not declined?("https://outlook.office365.com/owa/calendar/abc/def/calendar.ics", attendee: "dana@outlook.com")
    assert_not declined?("not a link at all", attendee: "dana@outlook.com")
  end
end
