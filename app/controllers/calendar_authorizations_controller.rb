# Where Google and Microsoft send people back after they allow us to read
# their calendar. Saves that as a CalendarGrant for
# CalendarConnectionsController to claim.
#
# Not an ApplicationController: from the iOS / Android app this runs in the
# provider's browser sheet, where nobody is signed in to us.
class CalendarAuthorizationsController < ActionController::Base
  include NativeSignInSheet

  def create
    grant = CalendarGrant.create_from_omniauth!(request.env.fetch("omniauth.auth"))
    keep_session_in_sheet
    cookies[:calendar_grant] = { value: grant.token, expires: CalendarGrant::LIFETIME, httponly: true, secure: request.ssl?, same_site: :lax }
    redirect_to calendar_connection_path
  rescue ActiveRecord::RecordInvalid
    keep_session_in_sheet
    redirect_to new_calendar_source_path(not_connected: true)
  end
end
