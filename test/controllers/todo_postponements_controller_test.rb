require "test_helper"

class TodoPostponementsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @household = households(:one)
    @household.update!(todo_time_period: "week", todo_hours_per_week: 1)
    @week = Todo.current_week_start(@household)
    plan_todo("Paint", 30, assignee: household_members(:alice))
    @rake    = plan_todo("Rake", 50, priority: :low)
    @sweep   = plan_todo("Sweep", 40, priority: :low)
    @gutters = plan_todo("Clean gutters", 30, priority: :high)
    sign_in users(:one) # alice, the owner
  end

  test "the board's button moves the listed to-dos back to To-Do and updates every board" do
    get todos_url
    streams = capture_turbo_stream_broadcasts([ @household, "todos_gantt" ]) { submit(button) }

    assert_response :success
    assert_postponed @rake, @sweep
    assert_equal [ "in_progress", @week ], @gutters.reload.values_at(:status, :planned_week)

    assert_equal %w[todo_budget gantt_chart], streams.map { |stream| stream["target"] }
    assert_empty streams.first.css("li")
    assert_no_match(/Rake|Sweep/, streams.last.to_html)

    assert_select "turbo-stream[action=replace][target=todo_column_todo]" do
      assert_select "#todos_todo #todo_#{@rake.id}", 1
      assert_select "#todos_todo #todo_#{@sweep.id}", 1
    end
    assert_select "turbo-stream[action=replace][target=todo_column_in_progress]" do
      assert_select "#todo_#{@rake.id}, #todo_#{@sweep.id}", 0
      assert_select "#todo_#{@gutters.id}", 1
    end
    assert_select "turbo-stream[action=replace][target=todo_budget] li", 0
    assert_select "turbo-stream[action=replace][target=gantt_chart] [data-controller=gantt]", 1
  end

  test "the button in a broadcast list works with forgery protection on, using the page's token" do
    with_forgery_protection do
      list = capture_turbo_stream_broadcasts([ @household, "todos_gantt" ]) { Todo.broadcast_gantt(@household) }.first
      get todos_url
      token = css_select("meta[name=csrf-token]").first["content"]

      submit(button(list))
      assert_response :unprocessable_entity
      assert_equal "in_progress", @rake.reload.status

      submit(button(list), "X-CSRF-Token" => token) # as Turbo sends it
      assert_response :success
      assert_postponed @rake, @sweep
    end
  end

  test "from plan-week it redraws the step for its week" do
    next_week = @week + 7
    @household.todos.update_all(planned_week: next_week)

    get plan_week_step_url(section: "todos", week: next_week)
    submit(button)

    assert_postponed @rake, @sweep
    assert_select "turbo-stream[action=replace][target=plan_week_todos][method=morph]" do
      assert_select "#backlog_todos #plan_todo_#{@rake.id}", 1
      assert_select "#planned_todos #plan_todo_#{@rake.id}", 0
      assert_select "#planned_todos #plan_todo_#{@gutters.id}", 1
      assert_select "#todo_budget li", 0
    end
  end

  test "once nobody's over a stale click moves nothing and brings the page up to date" do
    get todos_url
    stale = button
    @household.update!(todo_hours_per_week: 5)

    submit(stale)

    assert_response :success
    assert_equal %w[in_progress], [ @rake, @sweep, @gutters ].map { |todo| todo.reload.status }.uniq
    assert_select "turbo-stream[action=replace][target=todo_budget] li", 0
  end

  test "clicking again doesn't move to-dos that weren't listed" do
    @gutters.update!(estimated_time_to_complete: 200)
    get todos_url
    listed = button

    2.times { submit(listed) }

    assert_postponed @rake, @sweep
    assert_equal "in_progress", @gutters.reload.status
  end

  test "a person's button moves only that person's listed to-dos, and only while they're over" do
    alice = household_members(:alice)
    shed  = plan_todo("Build shed", 50, assignee: alice, priority: :low)
    get todos_url
    for_alice = css_select("#todo_budget form[action='#{todo_postponement_path}']").first

    submit(for_alice)
    assert_response :success
    assert_postponed shed
    assert_equal alice, shed.assignee
    assert_equal %w[in_progress], @household.todos.where(title: [ "Paint", "Rake", "Sweep", "Clean gutters" ]).pluck(:status).uniq
    assert_select "turbo-stream[action=replace][target=todo_column_todo] #todo_#{shed.id}", text: /Alice/

    shed.move_to_column!("in_progress")
    shed.apply_status_side_effects!("todo")
    @household.update!(todo_hours_per_week: 5)
    submit(for_alice)
    assert_response :success
    assert_equal "in_progress", shed.reload.status
  end

  test "a person's button doesn't move to-dos that are someone else's now" do
    shed = plan_todo("Build shed", 90, assignee: household_members(:alice))
    shed.update!(assignee: household_members(:one))

    post todo_postponement_url, params: { todo_ids: [ shed.id ], member_id: household_members(:alice).id, week: @week.iso8601 }, as: :turbo_stream
    assert_response :success
    assert_equal "in_progress", shed.reload.status
  end

  test "someone in another household is rejected" do
    post todo_postponement_url, params: { todo_ids: [ @rake.id ], member_id: household_members(:carol).id, week: @week.iso8601 }, as: :turbo_stream

    assert_response :not_found
    assert_equal "in_progress", @rake.reload.status
  end

  test "to-dos that aren't postponable stay put" do
    post todo_postponement_url, params: { todo_ids: [ @rake.id, @gutters.id ], week: @week.iso8601 }, as: :turbo_stream

    assert_postponed @rake
    assert_equal %w[in_progress], [ @sweep, @gutters ].map { |todo| todo.reload.status }.uniq
  end

  test "without Turbo it goes back to the board" do
    post todo_postponement_url, params: { todo_ids: [ @rake.id ], week: @week.iso8601 }

    assert_redirected_to todos_url
    assert_postponed @rake
  end

  test "another household's to-do is rejected" do
    post todo_postponement_url, params: { todo_ids: [ @rake.id, todos(:two).id ], week: @week.iso8601 }, as: :turbo_stream

    assert_response :not_found
    assert_equal "in_progress", @rake.reload.status
  end

  test "limited members can't postpone" do
    sign_in users(:two) # bob
    assert_no_turbo_stream_broadcasts([ @household, "todos_gantt" ]) do
      post todo_postponement_url, params: { todo_ids: [ @rake.id ], week: @week.iso8601 }
    end

    assert_equal "in_progress", @rake.reload.status
  end

  test "a week that isn't a date is refused before anything changes" do
    post todo_postponement_url, params: { todo_ids: [ @rake.id ], week: "soon" }, as: :turbo_stream

    assert_response :bad_request
    assert_equal "in_progress", @rake.reload.status
  end

  private

  def plan_todo(title, minutes, assignee: nil, priority: :medium)
    @household.todos.create!(user: users(:one), title:, assignee:, priority:, status: "in_progress",
                             planned_week: @week, estimated_time_to_complete: minutes)
  end

  def assert_postponed(*todos)
    assert_equal [ [ "todo", nil ] ], todos.map { |todo| todo.reload.values_at(:status, :planned_week) }.uniq
  end

  def button(within = document_root_element) = within.at_css("#todo_budget form[action='#{todo_postponement_path}']")

  # Clicks a button_to: sends its fields the way Turbo does.
  def submit(form, headers = {})
    fields = form.css("input[name]").map { |input| [ input["name"], input["value"] ] }
    post form["action"], params: URI.encode_www_form(fields),
         headers: { "Accept" => "text/vnd.turbo-stream.html, text/html", **headers }
  end

  def with_forgery_protection
    was = ActionController::Base.allow_forgery_protection
    ActionController::Base.allow_forgery_protection = true
    yield
  ensure
    ActionController::Base.allow_forgery_protection = was
  end
end
