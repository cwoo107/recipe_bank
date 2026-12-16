require "test_helper"

class DashboardControllerTest < ActionDispatch::IntegrationTest
  test "signed-in root redirects to the dashboard" do
    sign_in users(:one)
    get root_url
    assert_redirected_to dashboard_url
  end

  test "shows an empty-state card for a household with nothing planned this week" do
    sign_in users(:three) # carol, household :two has no data for the current week
    todos(:two).update!(status: "todo") # its fixture sits in "To-Do This Week"

    get dashboard_url
    assert_response :success
    assert_select "a", text: "Plan your week"
  end

  # Next week, since a planned current week shows the bento grid instead.
  test "shows a real summary for a household with data that week" do
    household = households(:one)
    next_week = Date.current.beginning_of_week + 7
    household.meals.create!(user: users(:one), recipe: recipes(:one), meal_name: "Dinner",
                             date: next_week, servings: 4)

    sign_in users(:one)
    get dashboard_url(date: next_week.iso8601)
    assert_response :success
    assert_select "p", text: /1 of 7 dinners planned/
  end

  test "a planned week gets the bento grid with today's meals, chores and the next to-do" do
    household = households(:one)
    today = Date.current
    household.meals.create!(user: users(:one), recipe: recipes(:one), meal_name: "Dinner", date: today, servings: 4)
    household.meals.create!(user: users(:one), meal_name: "Breakfast", note: "Bagels out", date: today)
    household.meals.create!(user: users(:one), meal_name: "Dinner", note: "Leftovers", date: today)
    chore = household.chores.create!(name: "Water plants", frequency: "weekly")
    household.weekly_chores.create!(chore: chore, week_start: today.beginning_of_week, scheduled_date: today)
    todo = household.todos.create!(user: users(:one), title: "Fix the gate", status: "in_progress", planned_week: today.beginning_of_week, position: -1)

    sign_in users(:one)
    get dashboard_url
    assert_response :success

    assert_select "h2", text: "Up next"
    # The week for desktop and today for phones, and no section cards.
    assert_select "h2", text: /This week\s*Today/
    assert_select "section[aria-labelledby^=section-]", count: 0
    assert_select "#dashboard_up_next #dashboard_todo_#{todo.id} input[type=checkbox]"
    assert_select "#dashboard_up_next [id^=dashboard_todo_]", count: [ Todo.up_next(household).size, 2 ].min
    # Breakfast, lunch, dinner across; both dinners stacked in theirs.
    assert_select "section", text: /Today's menu.*Breakfast.*Bagels out.*Lunch.*Nothing planned.*Dinner.*(#{recipes(:one).title}.*Leftovers|Leftovers.*#{recipes(:one).title})/m
    assert_select "section", text: /Today's chores.*Water plants/m
    # Chores, then the to-do, down the right; meals across the bottom.
    headings = css_select("h2").map { |h| h.text.strip }
    assert_equal [ "Today's chores", "Up next", "Today's menu" ], headings & [ "Today's chores", "Up next", "Today's menu" ]
  end

  test "narrower screens list today's events, all-day first then by time, in their calendar's color" do
    household = households(:one)
    noon   = Time.zone.now.noon
    family = calendar_sources(:one)
    work   = household.calendar_sources.create!(user: users(:one), name: "Work", provider: "ical", color: "seafoam",
                                                ical_url: "https://example.com/work.ics")
    add = ->(source, title, starts_at, ends_at, **attrs) do
      household.calendar_events.create!(calendar_source: source, user: users(:one), title:, starts_at:, ends_at:, **attrs)
    end
    add.(work, "Standup", noon + 2.hours, noon + 3.hours, location: "Room 4")
    add.(family, "Piano", noon - 2.hours, noon - 1.hour)
    add.(family, "Grandma visits", noon.beginning_of_day, noon.beginning_of_day + 1.day, all_day: true)
    add.(family, "Tomorrow's thing", noon + 1.day, noon + 25.hours)
    household.meals.create!(user: users(:one), recipe: recipes(:one), meal_name: "Dinner", date: Date.current, servings: 4)

    sign_in users(:one)
    get dashboard_url

    items = css_select(".lg\\:hidden > #todays_events > li")
    assert_equal 3, items.size
    assert_match(/All day.*Grandma visits/m, items[0].text)
    assert_match(/10:00–11:00 am.*Piano.*#{family.name}/m, items[1].text)
    assert_match(/2:00–3:00 pm.*Standup.*Work · Room 4/m, items[2].text)
    assert_select items[1], "button.bg-olive-100 .bg-olive-500"
    assert_select items[2], "button.bg-seafoam-100 .bg-seafoam-500"
  end

  test "no bento grid while nothing's planned, or for another week" do
    sign_in users(:three) # household :two has nothing this week
    todos(:two).update!(status: "todo")
    get dashboard_url
    assert_select "h2", text: "Up next", count: 0

    sign_in users(:one)
    households(:one).meals.create!(user: users(:one), recipe: recipes(:one), meal_name: "Dinner",
                                   date: Date.current.beginning_of_week + 7, servings: 4)
    get dashboard_url(date: (Date.current.beginning_of_week + 7).iso8601)
    assert_select "h2", text: "Up next", count: 0
  end

  test "landing on the dashboard turns off currently_planning" do
    sign_in users(:one)
    plan = WeeklyPlan.current_for(households(:one))
    plan.update!(currently_planning: true)

    get dashboard_url
    refute plan.reload.currently_planning?
  end

  test "landing on the dashboard ends a planning session for any week" do
    sign_in users(:one)
    plan = WeeklyPlan.current_for(households(:one), week_start: Date.current.beginning_of_week + 7)
    plan.update!(currently_planning: true)

    get dashboard_url
    refute plan.reload.currently_planning?
  end

  test "offers next week once this week is planned" do
    sign_in users(:one)
    plan = WeeklyPlan.current_for(households(:one))
    Dashboard.planner_section_keys.each { |k| plan.section(k).mark!("done", by: users(:one)) }

    get dashboard_url
    assert_select "a[href='#{plan_week_path(week: Date.current.beginning_of_week + 7)}']", text: "Plan next week"
  end
end
