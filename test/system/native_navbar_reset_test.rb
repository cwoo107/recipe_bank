require "application_system_test_case"

# Going back in the iOS / Android app after a save (native_navbar_reset.js):
# while the screen is fetched again, the page being left must not still offer
# its own bar. The app's shell isn't here, so this marks the page as the app
# does (data-native-app) and checks the signals the shell would read.
class NativeNavbarResetTest < ApplicationSystemTestCase
  include Warden::Test::Helpers

  SEGMENTS = "[data-native-navbar] [data-native-segment]".freeze

  setup    { login_as users(:one), scope: :user }
  teardown { Warden.test_reset! }

  test "going back after a save drops the calendar's segments before the dashboard arrives" do
    open_calendar_from_dashboard(native: true)
    go_back_with_slow_response

    assert_no_selector SEGMENTS, visible: :all
    assert_no_selector "[data-native-fab], [data-native-navbar-logo]", visible: :all
    assert_equal "Calendar", page.title.split(" — ").first # still the page being left

    execute_script("window.releaseFetch()")
    assert_selector "[data-native-navbar] [data-native-title='More']", visible: :all
    assert_equal "Dashboard", page.title

    # Opened again, the calendar has its bar back.
    execute_script("Turbo.visit('/calendar/day')")
    assert_selector SEGMENTS, count: 3, visible: :all
  end

  test "the website is left alone" do
    open_calendar_from_dashboard(native: false)
    go_back_with_slow_response

    assert_selector SEGMENTS, count: 3, visible: :all
    execute_script("window.releaseFetch()")
    assert_title "Dashboard"
  end

  private

  def open_calendar_from_dashboard(native:)
    visit dashboard_path
    execute_script("document.documentElement.dataset.nativeApp = ''") if native
    execute_script("Turbo.visit('/calendar/day')")
    assert_selector SEGMENTS, count: 3, visible: :all
  end

  # What a save does (clears Turbo's cache), then Back with the response held.
  def go_back_with_slow_response
    execute_script(<<~JS)
      Turbo.cache.clear()
      const realFetch = window.fetch
      const released = new Promise((resolve) => window.releaseFetch = resolve)
      window.fetch = async (...args) => { window.fetchHeld = true; await released; return realFetch(...args) }
      history.back()
    JS
    Timeout.timeout(5) { sleep 0.05 until evaluate_script("window.fetchHeld === true") }
  end
end
