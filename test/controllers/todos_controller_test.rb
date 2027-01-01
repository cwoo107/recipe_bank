require "test_helper"

class TodosControllerTest < ActionDispatch::IntegrationTest
  setup do
    @todo = todos(:one) # belongs to household :one (alice + bob)
    sign_in users(:one) # alice
  end

  test "should get index" do
    get todos_url
    assert_response :success
  end

  test "should create todo" do
    assert_difference("Todo.count") do
      post todos_url, params: { todo: { title: "New task", priority: "medium", status: "todo" } }
    end

    assert_equal households(:one), Todo.last.household
  end

  test "should update todo" do
    patch todo_url(@todo), params: { todo: { title: "Updated" } }
    assert_redirected_to todos_url
    assert_equal "Updated", @todo.reload.title
  end

  test "should destroy todo" do
    assert_difference("Todo.count", -1) do
      delete todo_url(@todo)
    end
  end

  test "an admin in the same household can edit someone else's todo" do
    household_members(:one).update!(role: :admin)
    sign_in users(:two) # bob, now an admin in household :one

    patch todo_url(@todo), params: { todo: { title: "Bob edited this" } }
    assert_redirected_to todos_url
    assert_equal "Bob edited this", @todo.reload.title
  end

  test "a user in a different household cannot edit the todo" do
    sign_in users(:three) # carol, household :two

    patch todo_url(@todo), params: { todo: { title: "Should not work" } }
    assert_response :not_found
  end

  # ── Weekly planning ──

  test "the board shows the week's time and the new columns" do
    get todos_url
    assert_select "#todo_budget"
    assert_select "h2", text: "To-Do This Week"
    assert_select "h2", text: "Completed"
    assert_select "[role=status]", 0
    assert_no_match(/set aside for to-dos|You've (planned|set aside)/, response.body)
  end

  test "plan adds a to-do to the week being planned" do
    next_week = Date.current.beginning_of_week + 7
    patch plan_todo_url(@todo), params: { plan: "add", week: next_week.iso8601 }

    @todo.reload
    assert_equal "in_progress", @todo.status
    assert_equal next_week, @todo.planned_week
  end

  test "plan marks a carried-over to-do complete in the week it was planned for" do
    last_week = Date.current.beginning_of_week - 7
    @todo.update!(status: "in_progress", planned_week: last_week, estimated_time_to_complete: 30)

    patch plan_todo_url(@todo), params: { plan: "complete", week: (last_week + 7).iso8601 }

    @todo.reload
    assert_equal "done", @todo.status
    assert_equal last_week, @todo.planned_week
    assert_equal 30, @todo.actual_time_to_complete
  end

  test "plan can put a to-do back in the To-Do column" do
    @todo.update!(status: "in_progress", planned_week: Date.current.beginning_of_week)
    patch plan_todo_url(@todo), params: { plan: "remove", week: Date.current.beginning_of_week.iso8601 }

    assert_equal "todo", @todo.reload.status
    assert_nil @todo.planned_week
  end

  test "reordering part of a column keeps the rest of it where it was" do
    household = households(:one)
    a, b, c = %w[A B C].map do |title|
      household.todos.create!(user: users(:one), title:, priority: :medium, status: "in_progress")
    end

    post reorder_todos_url, params: { status: "in_progress", order: [ c.id, a.id ] }, as: :json

    assert_equal [ c, b, a ], household.todos.where(id: [ a, b, c ]).ordered.to_a
  end

  test "tag names set the to-do's tags from the household's own" do
    mine   = households(:one).todo_tags.create!(name: "Yard")
    theirs = households(:two).todo_tags.create!(name: "Garage")
    @todo.tags << mine

    patch todo_url(@todo), params: { todo: { tag_names: "Garage" } }

    assert_equal [ "Garage" ], @todo.reload.tags.map(&:name)
    assert_not_includes @todo.tags, theirs # household :one got its own
    assert_not_includes @todo.tags, mine   # taken off
  end

  test "the time for to-dos can be changed from the board" do
    patch todo_budget_url, params: { household: { todo_hours_per_week: "7.5" } }, headers: { "HTTP_REFERER" => todos_url }

    assert_redirected_to todos_url
    assert_equal 450, households(:one).reload.todo_minutes_per_week
  end

  test "planning a to-do redraws the plan-week step in place" do
    patch plan_todo_url(@todo), params: { plan: "add", week: Date.current.beginning_of_week.iso8601 }, as: :turbo_stream

    assert_response :success
    assert_select "turbo-stream[action=replace][target=plan_week_todos][method=morph]"
    assert_select "#planned_todos #plan_todo_#{@todo.id}"
  end

  test "reordering from plan-week sends back the highlights and chart" do
    post reorder_todos_url(status: "in_progress", week: Date.current.beginning_of_week.iso8601),
         params: { order: [ @todo.id ] }, as: :json, headers: { "Accept" => "text/vnd.turbo-stream.html" }

    assert_response :success
    assert_select "turbo-stream[action=replace][target=todo_budget]"
    assert_select "turbo-stream[action=replace][target=gantt_chart]"
  end

  test "changing the time for to-dos swaps the highlights and chart in place" do
    patch todo_budget_url, params: { household: { todo_hours_per_week: "7.5" } }, as: :turbo_stream

    assert_response :success
    assert_select "turbo-stream[action=replace][target=todo_budget]"
    assert_select "turbo-stream[action=replace][target=gantt_chart]"
  end

  # ── Time by person ──

  test "the board highlights to-dos one person has time for, and the lowest priority of anyone over" do
    set_aside_an_hour_each
    plan_todo("Build shed", 90, assignee: household_members(:alice))
    plan_todo("Rake", 50)

    get todos_url
    assert_highlights "Alice 1 30m over", "More to-dos than Alice has time for. This is the lowest priority:",
                      "Build shed Medium Alice Est. 1h 30m",
                      "Save for next week",
                      "Ready to assign 1", "Only one person has enough time left for this unassigned to-do:",
                      "Rake Medium Unassigned Est. 50m Bob has 1h left Assign to Bob"
  end

  test "unassigned to-dos over the time left are over for everyone" do
    set_aside_an_hour_each
    plan_todo("Rake", 150)

    get todos_url
    assert_highlights "Unassigned 1 30m over", "More to-dos than everyone has time left for. This is the lowest priority:",
                      "Rake Medium Unassigned Est. 2h 30m",
                      "Save for next week"
  end

  test "with one person the highlights are about the whole week" do
    set_aside_an_hour_each
    household_members(:one).destroy!
    plan_todo("Rake", 90)

    get todos_url
    assert_highlights "The week 1 30m over", "More to-dos than the time set aside. This is the lowest priority:",
                      "Rake Medium Unassigned Est. 1h 30m",
                      "Save for next week"
    assert_select "#todo_budget_form span", text: "Time for to-dos"
  end

  test "with nothing to highlight the list is there, hidden and empty" do
    get todos_url
    assert_select "#todo_budget.hidden", 1
    assert_highlights
  end

  test "someone over comes before everyone over, whose button covers only the to-dos above it" do
    set_aside_an_hour_each
    plan_todo("Rake", 40)
    plan_todo("Sweep", 40)
    plan_todo("Build shed", 90, assignee: household_members(:alice))

    get todos_url
    fits = "Bob has 1h left Assign to Bob"
    assert_highlights "Alice 1 30m over", "More to-dos than Alice has time for. This is the lowest priority:",
                      "Build shed Medium Alice Est. 1h 30m",
                      "Save for next week",
                      "Unassigned 2 20m over", "More to-dos than everyone has time left for. These are the lowest priority:",
                      "Rake Medium Unassigned Est. 40m #{fits}", "Sweep Medium Unassigned Est. 40m #{fits}",
                      "Save for next week"
  end

  test "what's only there to be assigned is hidden from limited members" do
    set_aside_an_hour_each
    plan_todo("Build shed", 90, assignee: household_members(:alice))
    plan_todo("Rake", 50)
    sign_in users(:two)

    get todos_url
    assert_select "body[data-limited] #todo_budget li", 2
    assert_select "#todo_budget div:not(.admin-only) > ul > li", text: /Build shed/, count: 1
    assert_select "#todo_budget div.admin-only > ul > li", text: /Rake/, count: 1
    assert_select "#todo_budget_form", 0
  end

  test "with only to-dos to assign the whole list is hidden from limited members" do
    set_aside_an_hour_each
    plan_todo("Paint", 30, assignee: household_members(:alice))
    plan_todo("Rake", 50)
    sign_in users(:two)

    get todos_url
    assert_select "#todo_budget.admin-only", 1
  end

  test "the button to save to-dos for next week is hidden from limited members" do
    set_aside_an_hour_each
    plan_todo("Rake", 150)
    sign_in users(:two)

    get todos_url
    assert_select "body[data-limited] #todo_budget:not(.admin-only) form.admin-only[action='#{todo_postponement_path}']", 1
  end

  test "a to-do of someone over is offered to each person with enough time for it, if anyone" do
    set_aside_an_hour_each
    households(:one).household_members.create!(name: "Sam", todo_hours_per_week: 2)
    plan_todo("Build shed", 90, assignee: household_members(:alice))
    get todos_url
    line = "More to-dos than Alice has time for. This is the lowest priority:"
    assert_highlights "Alice 1 30m over", line, "Build shed Medium Alice Est. 1h 30m Sam has 2h left Assign to Sam", "Save for next week"

    Todo.find_by!(title: "Build shed").update!(estimated_time_to_complete: 130)
    get todos_url
    assert_highlights "Alice 1 1h 10m over", line, "Build shed Medium Alice Est. 2h 10m", "Save for next week"
    assert_select "#todo_budget li form", 0
  end

  test "planning another week, to-dos are saved for later rather than next week" do
    set_aside_an_hour_each
    next_week = Todo.current_week_start(households(:one)) + 7
    plan_todo("Rake", 90, assignee: household_members(:alice)).update!(planned_week: next_week)

    get plan_week_step_url(section: "todos", week: next_week)
    assert_select "#todo_budget ul + form", text: /\A\s*Save for later\s*\z/, count: 1
  end

  test "the time stepper is for each person's amount" do
    get todos_url
    assert_select "#todo_budget_form span", text: "Time for to-dos per person"
  end

  test "the chart groups the week's to-dos by person, then unassigned ones" do
    set_aside_an_hour_each
    plan_todo("Paint", 45, assignee: household_members(:alice))
    plan_todo("Rake", 50)
    groups = [ [ "Alice", "45m / 1h · 15m left", [ "Paint" ] ],
               [ "Bob", "0m / 1h · 1h left", [] ],
               [ "Unassigned", "50m / 1h 15m · 25m left", [ "Rake" ] ] ]

    get todos_url
    assert_select "#gantt_chart canvas", 1
    assert_equal groups, chart_groups(document_root_element)

    get plan_week_step_url(section: "todos", week: Todo.current_week_start(households(:one)))
    assert_select "#gantt_chart canvas", 1
    assert_equal groups, chart_groups(document_root_element)
  end

  test "with one person the chart has no groups" do
    set_aside_an_hour_each
    household_members(:one).destroy!
    plan_todo("Rake", 50)

    get todos_url
    assert_equal [ [ nil, nil, [ "Rake" ] ] ], chart_groups(document_root_element)
  end

  test "with nothing planned the chart says so" do
    get todos_url
    assert_select "#gantt_chart canvas", 0
    assert_select "#gantt_chart p", text: /Nothing planned for this week/
  end

  test "giving a to-do to someone moves it to their group on everyone's board" do
    set_aside_an_hour_each
    todo = plan_todo("Rake", 45)

    chart = broadcast_replacement("gantt_chart") do
      patch todo_url(todo), params: { todo: { assignee_id: household_members(:one).id } }, as: :turbo_stream
    end
    assert_equal [ [], [ "Rake" ], [] ], chart_groups(chart).map(&:last)
  end

  test "adding, moving, completing and deleting a to-do each update the highlights" do
    set_aside_an_hour_each
    bob = household_members(:one)
    over = [ "Bob 1 15m over", "More to-dos than Bob has time for. This is the lowest priority:", "Rake Medium Bob Est. 1h 15m",
             "Save for next week" ]

    list = broadcast_highlights do
      post todos_url, params: { todo: { title: "Rake", status: "in_progress", assignee_id: bob.id, estimated_minutes: 75 } }, as: :turbo_stream
    end
    assert_highlights(*over, within: list)
    todo = Todo.find_by!(title: "Rake")

    assert_highlights within: broadcast_highlights { post move_todo_url(todo), params: { status: "todo", position: 1 } }
    assert_highlights(*over, within: broadcast_highlights { post move_todo_url(todo), params: { status: "in_progress", position: 1 } })
    assert_highlights within: broadcast_highlights { post move_todo_url(todo), params: { status: "done", position: 1 } }

    post move_todo_url(todo), params: { status: "in_progress", position: 1 }
    assert_highlights within: broadcast_highlights { delete todo_url(todo), as: :turbo_stream }
  end

  test "changing the time, reordering and planning send back the highlights" do
    set_aside_an_hour_each
    week = Todo.current_week_start(households(:one)).iso8601
    todo = plan_todo("Rake", 105, assignee: household_members(:one))
    over = [ "Bob 1 15m over", "More to-dos than Bob has time for. This is the lowest priority:", "Rake Medium Bob Est. 1h 45m",
             "Save for next week" ]

    patch todo_budget_url, params: { household: { todo_hours_per_week: "1.5" } }, as: :turbo_stream
    assert_highlights(*over)

    post reorder_todos_url(status: "in_progress", week:), params: { order: [ todo.id ] }, as: :json,
         headers: { "Accept" => "text/vnd.turbo-stream.html" }
    assert_highlights(*over)

    patch plan_todo_url(todo), params: { plan: "remove", week: }, as: :turbo_stream
    assert_select "#plan_week_todos #todo_budget"
    assert_highlights
  end

  test "ticking an Up next to-do on the dashboard completes it and brings in the next one" do
    household = households(:one)
    household.todos.where(status: "in_progress").update_all(status: "todo")
    week = Todo.current_week_start(household)
    first, second, third = %w[First Second Third].each_with_index.map do |title, i|
      household.todos.create!(user: users(:one), title: title, status: "in_progress", planned_week: week, position: i + 1)
    end

    post move_todo_url(first, from: "dashboard"), params: { status: "done" }, as: :turbo_stream
    assert_response :success
    assert first.reload.completed?
    assert_select "turbo-stream[action=remove][target=dashboard_todo_#{first.id}]"
    assert_select "turbo-stream[action=append][target=dashboard_up_next]" do
      assert_select "template", text: /#{third.title}/
    end

    # With only one left, nothing comes in after it.
    post move_todo_url(second, from: "dashboard"), params: { status: "done" }, as: :turbo_stream
    post move_todo_url(third, from: "dashboard"), params: { status: "done" }, as: :turbo_stream
    assert_select "turbo-stream[action=remove][target=dashboard_todo_#{third.id}]"
    assert_select "turbo-stream[action=append]", count: 0
  end

  test "deleting an Up next to-do from the dashboard swaps in the next one" do
    household = households(:one)
    household.todos.where(status: "in_progress").update_all(status: "todo")
    week = Todo.current_week_start(household)
    first, _second, third = %w[First Second Third].each_with_index.map do |title, i|
      household.todos.create!(user: users(:one), title: title, status: "in_progress", planned_week: week, position: i + 1)
    end

    delete todo_url(first, from: "dashboard"), as: :turbo_stream
    assert_select "turbo-stream[action=remove][target=dashboard_todo_#{first.id}]"
    assert_select "turbo-stream[action=append][target=dashboard_up_next] template", text: /#{third.title}/
  end

  private

  def set_aside_an_hour_each
    households(:one).update!(todo_time_period: "week", todo_hours_per_week: 1)
  end

  def plan_todo(title, minutes, assignee: nil)
    households(:one).todos.create!(user: users(:one), title:, assignee:, priority: :medium, status: "in_progress",
                                   planned_week: Todo.current_week_start(households(:one)), estimated_time_to_complete: minutes)
  end

  # The highlights as the board's live updates last sent them.
  def broadcast_highlights(&) = broadcast_replacement("todo_budget", &)

  def broadcast_replacement(target, &)
    streams = capture_turbo_stream_broadcasts([ households(:one), "todos_gantt" ], &)
    streams.reverse.find { |stream| stream["target"] == target }.at_css("template")
  end

  # Each group's name, numbers and to-dos.
  def chart_groups(within)
    data = JSON.parse(within.at_css("#gantt_chart [data-controller=gantt]")["data-gantt-data-value"])
    data["groups"].map { |group| [ group["name"], group["numbers"], group["rows"].map { |row| row["title"] } ] }
  end

  # Each column of the list: its heading, what's happening, its to-dos, then its button.
  def assert_highlights(*lines, within: document_root_element)
    assert_equal lines, within.css("#todo_budget h3, #todo_budget h3 + p, #todo_budget li, #todo_budget ul + form").map { |line| line.text.squish }
  end
end
