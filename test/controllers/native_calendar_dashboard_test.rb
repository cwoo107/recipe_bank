require "test_helper"

# The Calendar, Dashboard, "Plan your week" and Print screens in the iOS /
# Android app (Ruby Native, Advanced Mode) — see native_meals_test.rb for the
# pattern — and proof the website doesn't change.
class NativeCalendarDashboardTest < ActionDispatch::IntegrationTest
  NATIVE = { "User-Agent" => "Ruby Native iOS" }.freeze
  STREAM = { "Accept" => "text/vnd.turbo-stream.html, text/html, application/xhtml+xml" }.freeze

  setup do
    @event  = calendar_events(:one)   # household :one, a local event on Feb 10 2026
    @source = calendar_sources(:one)
    sign_in users(:one)               # alice, an admin
  end

  # --- Calendar ---

  test "the calendar's previous / next match the other screens' buttons in the app only" do
    { day_calendars_path => "Day", week_calendars_path => "Week", month_calendars_path(year: 2026, month: 12) => "Month" }.each do |path, unit|
      get path, headers: NATIVE
      assert_response :success
      [ "Previous", "Next" ].each do |label|
        assert_select "a.bg-\\[\\#5f734c\\][data-turbo-action='replace'] span", text: "#{label} #{unit}", count: 1
      end

      get path
      assert_select "a span", text: "Previous #{unit}", count: 0
    end
  end

  test "the More menu opens the calendar on the day view, which renders without a redirect" do
    get dashboard_path, headers: NATIVE
    assert_select "[data-native-button][data-native-title='More'] [data-native-menu-item][data-native-title='Calendar'][data-native-href=?]", day_calendars_path

    get day_calendars_path, headers: NATIVE
    assert_response :success
  end

  test "each calendar view has the same three segments, the current one selected" do
    { day_calendars_path => "Day", week_calendars_path => "Week",
      month_calendars_path(year: 2026, month: 2) => "Month" }.each do |path, current|
      get path, headers: NATIVE

      assert_select "[data-native-navbar]", 1
      assert_select "[data-native-segment]", 3
      assert_select "[data-native-segment][data-native-selected]", 1
      assert_select "[data-native-segment][data-native-selected][data-native-title=?]", current
    end
  end

  test "short native titles; the web keeps its long <title>" do
    get day_calendars_path(date: "2026-02-10"), headers: NATIVE
    assert_select "[data-page-title='Tue, Feb 10']"
    assert_select "title", "Calendar — Tuesday, February 10, 2026"

    get week_calendars_path(date: "2026-02-10"), headers: NATIVE
    assert_select "[data-page-title='Feb 9 – 15']"

    get month_calendars_path(year: 2026, month: 2), headers: NATIVE
    assert_select "[data-page-title='February 2026']"
  end

  test "Today, Sync now, Print and the calendars are in the bar; New event is the floating button" do
    get day_calendars_path(date: "2026-02-10"), headers: NATIVE

    assert_select "[data-native-navbar] > [data-native-button][data-native-title='Today'][data-native-click='#calendar-today']"
    assert_select "[data-native-menu-item][data-native-title='Sync now'][data-native-click='#calendar-sync-now']"
    assert_select "[data-native-menu-item][data-native-title='Print calendar'][data-native-href]"
    assert_select "[data-native-menu-item][data-native-title=?][data-native-href=?]", "Edit #{@source.name}", edit_calendar_source_path(@source)
    assert_select "[data-native-menu-item][data-native-title='Add a calendar'][data-native-href=?]", new_calendar_source_path
    assert_select "[data-native-fab][data-native-title='New event'][data-native-href=?]", new_calendar_event_path(starts_at: "2026-02-10")
    # What the bar clicks stays on the page; the web header is hidden.
    assert_select "a#calendar-today[data-turbo-action='replace']"
    assert_select "button#calendar-sync-now"
    assert_select ".native-hidden h1"
  end

  test "prev / next replace the screen, with a tick" do
    get day_calendars_path(date: "2026-02-10"), headers: NATIVE
    assert_select "a[href=?][data-turbo-action='replace'][data-native-haptic='selection']", day_calendars_path(date: "2026-02-09")
    assert_select "a[href=?][data-turbo-action='replace'][data-native-haptic='selection']", day_calendars_path(date: "2026-02-11")

    get month_calendars_path(year: 2026, month: 2), headers: NATIVE
    # The header's arrows and the sidebar's mini-calendar.
    assert_select "a[href=?][data-turbo-action='replace']", month_calendars_path(year: 2026, month: 1), 2
  end

  test "tapping an event opens its page rather than a dialog or hover card" do
    [ day_calendars_path(date: "2026-02-10"), week_calendars_path(date: "2026-02-10"),
      month_calendars_path(year: 2026, month: 2) ].each do |path|
      get path, headers: NATIVE

      assert_select "a[href=?]", calendar_event_path(@event), minimum: 1
      assert_select "main dialog", 0
      assert_select "[role=tooltip]", 0
      assert_select "turbo-frame#calendar_event_#{@event.id}", 0
    end
  end

  test "the event page has a title and no dialog close button in the app" do
    get calendar_event_path(@event), headers: NATIVE

    assert_select "[data-page-title='Event']"
    assert_select "title", @event.title
    assert_select "a[href=?]", edit_calendar_event_path(@event)
    assert_select "button[data-action='dialog#close'].native-hidden"
  end

  test "limited members get no admin actions on the calendar" do
    sign_in users(:two) # bob, limited
    get day_calendars_path(date: "2026-02-10"), headers: NATIVE

    assert_select "[data-native-fab]", 0
    assert_select "[data-native-menu-item][data-native-title='Sync now']", 0
    assert_select "[data-native-menu-item][data-native-title='Add a calendar']", 0
    assert_select "[data-native-menu-item][data-native-title^='Edit ']", 0
    assert_select "[data-native-menu-item][data-native-title='Print calendar']"
  end

  # --- Event and calendar forms ---

  test "the event forms are native modals with Save in the bar" do
    get new_calendar_event_path, headers: NATIVE
    assert_select "[data-native-form]", 1
    assert_select "[data-page-title='New event']"
    assert_select "[data-native-submit-button][data-native-title='Save'][data-native-click='#calendar-event-submit']"
    assert_select "main form .native-hidden #calendar-event-submit"

    get edit_calendar_event_path(@event), headers: NATIVE
    assert_select "[data-page-title='Edit event']"
    assert_select "[data-native-submit-button][data-native-click='#calendar-event-submit']"
    assert_select "[data-native-button][data-native-title='More']", 0
  end

  test "saving an event closes the modal and refreshes the calendar" do
    post calendar_events_path, headers: NATIVE,
         params: { calendar_event: { title: "Piano", calendar_source_id: @source.id, starts_on: "2026-02-11", starts_time: "09:00", ends_on: "2026-02-11", ends_time: "10:00" } }
    assert_redirected_to turbo_refresh_historical_location_url

    patch calendar_event_path(@event), headers: NATIVE, params: { calendar_event: { title: "Dentist" } }
    assert_redirected_to turbo_refresh_historical_location_url
  end

  test "deleting an event from its page goes back; elsewhere it refreshes" do
    delete calendar_event_path(@event), headers: NATIVE.merge("Referer" => calendar_event_url(@event))
    assert_redirected_to turbo_recede_historical_location_url

    other = households(:one).calendar_events.create!(calendar_source: @source, user: users(:one), title: "Gone",
                                                     starts_at: Time.zone.local(2026, 2, 12, 9), ends_at: Time.zone.local(2026, 2, 12, 10))
    delete calendar_event_path(other), headers: NATIVE.merge("Referer" => day_calendars_url)
    assert_redirected_to turbo_refresh_historical_location_url
  end

  test "the calendar forms submit with Turbo in the app and close the modal" do
    get edit_calendar_source_path(@source), headers: NATIVE
    assert_select "[data-page-title='Edit calendar']"
    assert_select "[data-native-submit-button][data-native-click='#calendar-source-submit']"
    assert_select "#calendar-source-submit:not([data-turbo])"

    get new_calendar_source_path, headers: NATIVE
    assert_select "[data-page-title='Add calendar']"

    patch calendar_source_path(@source), headers: NATIVE.merge(STREAM), params: { calendar_source: { name: "Family", ical_url: "https://example.com/family.ics" } }
    assert_redirected_to turbo_refresh_historical_location_url
  end

  # --- Dashboard ---

  test "the dashboard's heading row is hidden, its buttons are menu items and the arrows replace" do
    get dashboard_path, headers: NATIVE

    assert_select "[data-page-title='Dashboard']"
    assert_select ".native-hidden h1"
    assert_select "[data-native-menu-item][data-native-title=\"Print this week's plan\"][data-native-href=?]",
                  new_week_print_path(week: Date.current.beginning_of_week)
    assert_select "a[data-turbo-action='replace'][data-native-haptic='selection']", 2
    assert_select "span", text: /This week ·/
  end

  test "to-do cards open the edit page in the app" do
    todo = households(:one).todos.create!(user: users(:one), title: "Fix the gate", status: "in_progress",
                                          planned_week: Date.current.beginning_of_week, position: -1)
    households(:one).meals.create!(user: users(:one), recipe: recipes(:one), meal_name: "Dinner", date: Date.current, servings: 4)
    get dashboard_path, headers: NATIVE

    assert_select "#dashboard_todo_#{todo.id} a[data-tap-edit-target='edit'][href=?]", edit_todo_path(todo)
    assert_select "#dashboard_todo_#{todo.id} dialog", 0
  end

  test "today's events list links to each event's page in the app" do
    event = households(:one).calendar_events.create!(calendar_source: @source, user: users(:one), title: "Piano",
                                                     starts_at: Time.zone.now.noon, ends_at: Time.zone.now.noon + 1.hour)
    households(:one).meals.create!(user: users(:one), recipe: recipes(:one), meal_name: "Dinner", date: Date.current, servings: 4)
    get dashboard_path, headers: NATIVE

    assert_select "#todays_events a[href=?]", calendar_event_path(event), text: /Piano/
    assert_select "#todays_events dialog", 0
  end

  # --- Plan your week ---

  test "the planner has a title per step, no back link, and steps replace each other" do
    get plan_week_step_path(section: "meals", week: Date.current.beginning_of_week), headers: NATIVE

    assert_select "[data-native-form]", 1
    assert_select "[data-page-title='Plan: Meals']"
    assert_select "a", text: /← Back/, count: 0
    assert_select "form[action^='#{plan_week_step_path(section: 'meals')}'][data-turbo-action='replace']", minimum: 2 # Continue, Skip
    assert_select "nav[aria-label='Progress'] a[data-turbo-action='replace']", minimum: 1
  end

  test "finishing the planner goes back instead of stacking the dashboard" do
    week = Date.current.beginning_of_week
    plan = WeeklyPlan.current_for(households(:one), week_start: week)
    (plan.planner_keys - [ "todos" ]).each { |key| plan.section(key).mark!("done", by: users(:one)) }

    patch plan_week_step_path(section: "todos", week: week), params: { status: "done" }, headers: NATIVE
    assert_redirected_to turbo_recede_historical_location_url
  end

  # --- Print ---

  test "the print page has a title, its week arrows replace, and it keeps its PDF form" do
    get new_week_print_path, headers: NATIVE

    assert_select "[data-page-title='Print plan']"
    assert_select "a[data-turbo-action='replace']", 2
    assert_select "form[target='_blank'][data-turbo='false']"
    assert_select "a", text: "Back to dashboard", count: 0
  end

  # --- The website is unchanged ---

  test "on the web: calendar chips keep their dialogs and nothing replaces" do
    get day_calendars_path(date: "2026-02-10")

    assert_select "[data-native-fab]", 0
    assert_select "button[data-action='dialog#open'][aria-describedby]", minimum: 1
    assert_select "div[data-controller='dialog event-stack event-tooltip']", minimum: 1
    assert_select "turbo-frame#calendar_event_#{@event.id}[src]"
    assert_select "a[data-turbo-action]", 0
  end

  test "on the web the calendar forms keep their redirects and the source form posts without Turbo" do
    get edit_calendar_source_path(@source)
    assert_select "#calendar-source-submit[data-turbo='false']"

    patch calendar_source_path(@source), params: { calendar_source: { name: "Family", ical_url: "https://example.com/family.ics" } }
    assert_redirected_to calendars_url

    delete calendar_event_path(@event), headers: { "Referer" => calendar_event_url(@event) }
    assert_redirected_to day_calendars_url(date: "2026-02-10")
  end

  test "on the web the dashboard, planner and print page are as before" do
    get dashboard_path
    assert_select "a[data-turbo-action]", 0
    assert_select "h1", text: /This\s*Week/

    get plan_week_step_path(section: "meals", week: Date.current.beginning_of_week)
    assert_select "[data-turbo-action]", 0
    assert_select "a", text: /← Back/

    get new_week_print_path
    assert_select "a", text: "Back to dashboard"
  end
end
