# The last step of connecting a calendar by signing in: adds the calendar
# that was just allowed (CalendarGrant) to the signed-in user's household.
#
# It's a GET because it's where the provider's redirects end up. The grant's
# token comes from a cookie, never the address, so a link can't be used to
# put someone else's calendar in your household.
class CalendarConnectionsController < ApplicationController
  def show
    # Not require_household_admin!, which goes back to the previous page:
    # here that's Google's or Microsoft's.
    return redirect_to root_path, alert: "Only household admins can do that." unless household_admin?

    grant = CalendarGrant.claimable.find_by(token: cookies[:calendar_grant].to_s)
    cookies.delete(:calendar_grant)
    return redirect_to new_calendar_source_path(not_connected: true) unless grant

    source = grant.connect!(current_user)
    redirect_to calendars_path, notice: "#{source.name} connected. Its events will appear in a moment."
  end
end
