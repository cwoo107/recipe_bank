# Whose calendar an iCal/ICS feed is, as far as the feed lets us tell — so
# CalendarSyncJob can leave out invitations the owner declined.
#
# A feed lists every attendee's response (ATTENDEE;PARTSTAT=DECLINED:mailto:…)
# but never says which attendee is the owner. We only count an address as the
# owner's when the feed itself names it:
#
# - the address in the feed link — Google's secret iCal address is
#   /calendar/ical/<calendar address>/private-…/basic.ics, and for a primary
#   calendar that's the account's email
# - the calendar's name (X-WR-CALNAME) when it's an email address, which is
#   what Google calls a primary calendar
#
# The app user who added the calendar is deliberately not used: a household
# shares calendars, so their email may well be a guest on someone else's.
# When no owner address shows up among the attendees, nothing is declined
# and the event is kept.
class CalendarFeedOwner
  EMAIL = /\A[^@\s\/]+@[^@\s\/]+\.[^@\s\/]+\z/

  def initialize(feed_url, calendar)
    @addresses = [ *addresses_in_link(feed_url), calendar_name(calendar) ].compact_blank.map(&:downcase).uniq
  end

  # True only when one of the owner's addresses answered DECLINED. Each
  # VEVENT carries its own attendees, so a series and its single-occurrence
  # edits (RECURRENCE-ID) are judged separately.
  def declined?(vevent)
    return false if @addresses.empty?

    Array(vevent.attendee).any? do |attendee|
      @addresses.include?(address(attendee)) &&
        Array(attendee.ical_params["partstat"]).first.to_s.casecmp?("declined")
    end
  end

  private

  def addresses_in_link(feed_url)
    path = URI.parse(feed_url.to_s.strip).path.to_s
    path.split("/").map { |segment| URI.decode_uri_component(segment) }.grep(EMAIL)
  rescue URI::Error, ArgumentError
    []
  end

  def calendar_name(calendar)
    name = calendar.custom_property("x_wr_calname").first.to_s.strip
    name if name.match?(EMAIL)
  end

  def address(attendee)
    attendee.to_s.strip.sub(/\Amailto:/i, "").downcase
  end
end
