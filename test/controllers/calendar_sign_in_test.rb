require "test_helper"

# Connecting a calendar by signing in to Google or Microsoft: the callback
# saves a CalendarGrant, and CalendarConnectionsController claims it.
class CalendarSignInTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  KEYS = %w[GOOGLE_CLIENT_ID GOOGLE_CLIENT_SECRET MICROSOFT_CLIENT_ID MICROSOFT_CLIENT_SECRET].freeze

  setup do
    @env = ENV.to_h.slice(*KEYS)
    KEYS.each { |key| ENV[key] = "test" }
    OmniAuth.config.test_mode = true
    @household = households(:one)
    sign_in users(:one) # alice
  end

  teardown do
    KEYS.each { |key| ENV[key] = @env[key] }
    %i[google_calendar microsoft_calendar].each { |strategy| OmniAuth.config.mock_auth.delete(strategy) }
    OmniAuth.config.test_mode = false
  end

  def mock_auth(strategy, uid: "acct-1", email: "alice@gmail.example", refresh_token: "refresh-1", scope: "openid #{CalendarSignIn::GOOGLE_SCOPE}")
    OmniAuth.config.mock_auth[strategy] = OmniAuth::AuthHash.new(
      provider: strategy.to_s, uid:, info: { email: }, credentials: { token: "t", refresh_token:, scope: }
    )
  end

  # To the provider and back, up to our callback's redirect.
  def authorize(strategy)
    post "/users/auth/#{strategy}"
    follow_redirect!
  end

  # Comes back from Google in the app's browser sheet, a separate signed-out
  # browser, and returns what the sheet hands to the app. Starts at the
  # callback, with the cookie RubyNative sets when the sheet opens.
  def finish_in_app_sheet
    scheme = "rubynative-com-example-app"
    sheet  = open_session
    sheet.cookies[RubyNative::OAuthMiddleware::COOKIE_NAME] =
      RubyNative::OAuthMiddleware.new(nil).send(:verifier).generate(scheme)
    sheet.get "/users/auth/google_calendar/callback"

    location = URI(sheet.response.headers["location"])
    assert_equal scheme, location.scheme
    RubyNative::OAuthMiddleware.read_token(Rack::Utils.parse_query(location.query)["token"])
  end

  test "signing in to Google connects the calendar and starts a sync" do
    mock_auth(:google_calendar)
    authorize(:google_calendar)
    assert_redirected_to calendar_connection_path

    assert_difference "@household.calendar_sources.count" do
      assert_enqueued_jobs(1, only: CalendarSyncJob) { follow_redirect! }
    end
    assert_redirected_to calendars_path

    source = @household.calendar_sources.find_by!(external_id: "acct-1")
    assert_equal [ "google", "alice@gmail.example", users(:one), "refresh-1" ],
                 [ source.provider, source.name, source.user, source.refresh_token ]
    assert_not_equal "olive", source.color, "a color the household isn't using yet"
    assert_empty CalendarGrant.all

    get calendar_connection_path
    assert_redirected_to new_calendar_source_path(not_connected: true)
  end

  test "signing in to Microsoft connects an Outlook calendar" do
    mock_auth(:microsoft_calendar, scope: nil)
    authorize(:microsoft_calendar)
    follow_redirect!

    assert_equal "outlook", @household.calendar_sources.find_by!(external_id: "acct-1").provider
  end

  test "signing in to the same account again reconnects its calendar" do
    source = @household.calendar_sources.create!(user: users(:one), provider: "google", name: "Mine", color: "honey",
                                                 external_id: "acct-1", refresh_token: "old", last_sync_error: "Sign in again")
    mock_auth(:google_calendar, refresh_token: "new")
    authorize(:google_calendar)

    assert_no_difference "CalendarSource.count" do
      assert_enqueued_jobs(1, only: CalendarSyncJob) { follow_redirect! }
    end
    source.reload
    assert_equal [ "Mine", "honey", "new", nil ], [ source.name, source.color, source.refresh_token, source.last_sync_error ]
  end

  test "nothing is connected without the calendar permission, or when they cancel" do
    mock_auth(:google_calendar, scope: "openid email")
    authorize(:google_calendar)
    assert_redirected_to new_calendar_source_path(not_connected: true)

    OmniAuth.config.mock_auth[:google_calendar] = :access_denied
    authorize(:google_calendar)
    assert_redirected_to new_calendar_source_path(not_connected: true)
    follow_redirect!
    assert_select "[role=alert]", /wasn't connected/
    assert_empty CalendarGrant.all
  end

  test "an expired grant, someone else's cookie-less visit, and limited members connect nothing" do
    mock_auth(:google_calendar)
    authorize(:google_calendar)
    CalendarGrant.sole.update_columns(created_at: 11.minutes.ago)

    assert_no_difference "CalendarSource.count" do
      follow_redirect!
      assert_redirected_to new_calendar_source_path(not_connected: true)

      CalendarGrant.sole.update_columns(created_at: Time.current)
      get calendar_connection_path
      assert_redirected_to new_calendar_source_path(not_connected: true)

      sign_in users(:two) # bob, a limited member
      authorize(:google_calendar)
      follow_redirect!
      assert_redirected_to root_path
    end
  end

  # The app signs in to the provider in a browser sheet with its own cookies,
  # and copies the cookies set by the last response there into the app.
  test "from the app, the sheet hands over the grant but not its signed-out session" do
    get calendars_path # signs alice in to the app itself, not the sheet
    mock_auth(:google_calendar)
    data = finish_in_app_sheet
    assert_equal calendar_connection_path, URI(data[:redirect_url]).path
    assert_equal [ "calendar_grant" ], data[:cookies].map { |cookie| cookie[/\A[^=]+/] }

    cookies[:calendar_grant] = CalendarGrant.sole.token
    assert_difference("@household.calendar_sources.count") { get calendar_connection_path }
  end

  test "from the app, cancelling doesn't hand over the sheet's session either" do
    get calendars_path
    OmniAuth.config.mock_auth[:google_calendar] = :access_denied
    data = finish_in_app_sheet
    assert_equal new_calendar_source_path, URI(data[:redirect_url]).path
    assert_empty data[:cookies]
  end

  test "the add page offers both ways, and only providers with keys" do
    get new_calendar_source_path
    assert_select "form[action='/users/auth/google_calendar']"
    assert_select "form[action='/users/auth/microsoft_calendar']"
    assert_select "#calendar-source-submit", count: 0

    get new_calendar_source_path(manual: "apple")
    assert_select "input[type=radio][value=apple][checked]"
    assert_select "#calendar-source-submit"

    ENV["MICROSOFT_CLIENT_ID"] = nil
    get new_calendar_source_path
    assert_select "form[action='/users/auth/microsoft_calendar']", count: 0

    ENV["GOOGLE_CLIENT_ID"] = nil
    get new_calendar_source_path
    assert_select "#calendar-source-submit"
  end

  test "a signed-in calendar's settings have no link, and its provider can't be changed" do
    source = @household.calendar_sources.create!(user: users(:one), provider: "google", name: "Mine", color: "honey",
                                                 external_id: "acct-1", refresh_token: "r")
    get edit_calendar_source_path(source)
    assert_response :success
    assert_select "input[name='calendar_source[ical_url]']", count: 0
    assert_select "form[action='/users/auth/google_calendar']"

    patch calendar_source_path(source), params: { calendar_source: { name: "Renamed", provider: "outlook" } }
    assert_equal [ "Renamed", "google" ], [ source.reload.name, source.provider ]
  end
end
