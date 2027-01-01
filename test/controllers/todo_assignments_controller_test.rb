require "test_helper"

class TodoAssignmentsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @household = households(:one)
    @household.update!(todo_time_period: "week", todo_hours_per_week: 1)
    @week = Todo.current_week_start(@household)
    @bob  = household_members(:one)
    plan_todo("Paint", 30, assignee: household_members(:alice))
    @todo = plan_todo("Rake", 45)
    sign_in users(:one) # alice, the owner
  end

  test "the board's button assigns the to-do and updates everyone's highlights and chart" do
    get todos_url
    form = css_select("#todo_budget form").sole

    streams = capture_turbo_stream_broadcasts([ @household, "todos_gantt" ]) { submit(form) }

    assert_response :success
    assert_equal @bob, @todo.reload.assignee
    assert_equal %w[todo_budget gantt_chart], streams.map { |stream| stream["target"] }
    assert_empty streams.first.css("li")
    assert_select "turbo-stream[action=replace][target=todo_#{@todo.id}] template", text: /Bob/
    assert_select "turbo-stream[action=replace][target=todo_budget] li", 0
    assert_select "turbo-stream[action=replace][target=gantt_chart] [data-controller=gantt]", 1
  end

  test "a to-do someone already has stays theirs, and the page is brought up to date" do
    sam = @household.household_members.create!(name: "Sam")
    @todo.update!(assignee: sam)

    patch todo_assignment_url(@todo), params: { assignee_id: @bob.id, week: @week.iso8601 }, as: :turbo_stream

    assert_response :success
    assert_equal sam, @todo.reload.assignee
    assert_select "turbo-stream[action=replace][target=todo_#{@todo.id}] template", text: /Sam/
    assert_select "turbo-stream[action=replace][target=todo_budget]", 1
    assert_select "turbo-stream[action=replace][target=gantt_chart]", 1
  end

  test "the button in a broadcast list works with forgery protection on, using the page's token" do
    with_forgery_protection do
      list = capture_turbo_stream_broadcasts([ @household, "todos_gantt" ]) { Todo.broadcast_gantt(@household) }.first
      form = list.at_css("form")
      get todos_url
      token = css_select("meta[name=csrf-token]").first["content"]

      submit(form)
      assert_response :unprocessable_entity
      assert_nil @todo.reload.assignee

      submit(form, "X-CSRF-Token" => token) # as Turbo sends it
      assert_response :success
      assert_equal @bob, @todo.reload.assignee
    end
  end

  test "assigning from plan-week redraws the step for its week" do
    next_week = @week + 7
    @household.todos.update_all(planned_week: next_week)

    get plan_week_step_url(section: "todos", week: next_week)
    submit(css_select("#todo_budget form").sole)

    assert_equal @bob, @todo.reload.assignee
    assert_equal next_week, @todo.planned_week
    assert_select "turbo-stream[action=replace][target=plan_week_todos][method=morph]" do
      assert_select "#planned_todos #plan_todo_#{@todo.id}", text: /Bob/
      assert_select "#todo_budget li", 0
    end
  end

  test "a to-do of someone over can be handed to someone else, once" do
    shed = plan_todo("Build shed", 50, assignee: household_members(:alice))
    sam  = @household.household_members.create!(name: "Sam")
    get todos_url
    to_bob, to_sam = [ @bob, sam ].map do |member|
      css_select("#todo_budget form[action='#{todo_assignment_path(shed)}']").find { |form| form.text.include?("Assign to #{member.name}") }
    end

    submit(to_bob)
    assert_response :success
    assert_equal @bob, shed.reload.assignee
    assert_select "turbo-stream[action=replace][target=todo_#{shed.id}] template", text: /Bob/

    submit(to_sam)
    assert_response :success
    assert_equal @bob, shed.reload.assignee
    assert_select "turbo-stream[action=replace][target=todo_#{shed.id}] template", text: /Bob/
  end

  test "a to-do that's been unassigned since isn't handed on" do
    patch todo_assignment_url(@todo), params: { assignee_id: @bob.id, current_assignee_id: household_members(:alice).id, week: @week.iso8601 }, as: :turbo_stream

    assert_response :success
    assert_nil @todo.reload.assignee
  end

  test "someone's to-do can't go to another household, or be handed on by a limited member" do
    alice = household_members(:alice)
    @todo.update!(assignee: alice)
    params = { current_assignee_id: alice.id, week: @week.iso8601 }

    patch todo_assignment_url(@todo), params: { assignee_id: household_members(:carol).id, **params }, as: :turbo_stream
    assert_response :not_found
    assert_equal alice, @todo.reload.assignee

    sign_in users(:two) # bob
    patch todo_assignment_url(@todo), params: { assignee_id: @bob.id, **params }
    assert_equal alice, @todo.reload.assignee
  end

  test "without Turbo it goes back to the board" do
    patch todo_assignment_url(@todo), params: { assignee_id: @bob.id, week: @week.iso8601 }

    assert_redirected_to todos_url
    assert_equal @bob, @todo.reload.assignee
  end

  test "someone from another household is rejected" do
    assert_no_turbo_stream_broadcasts([ @household, "todos_gantt" ]) do
      patch todo_assignment_url(@todo), params: { assignee_id: household_members(:carol).id, week: @week.iso8601 }, as: :turbo_stream
    end

    assert_response :not_found
    assert_nil @todo.reload.assignee
  end

  test "another household's to-do is rejected" do
    patch todo_assignment_url(todos(:two)), params: { assignee_id: @bob.id, week: @week.iso8601 }, as: :turbo_stream

    assert_response :not_found
    assert_nil todos(:two).reload.assignee
  end

  test "limited members can't assign" do
    sign_in users(:two) # bob
    patch todo_assignment_url(@todo), params: { assignee_id: @bob.id, week: @week.iso8601 }

    assert_nil @todo.reload.assignee
  end

  test "a week that isn't a date is refused before anything changes" do
    patch todo_assignment_url(@todo), params: { assignee_id: @bob.id, week: "soon" }, as: :turbo_stream

    assert_response :bad_request
    assert_nil @todo.reload.assignee
  end

  private

  def plan_todo(title, minutes, assignee: nil)
    @household.todos.create!(user: users(:one), title:, assignee:, priority: :medium, status: "in_progress",
                             planned_week: @week, estimated_time_to_complete: minutes)
  end

  # Clicks a button_to: sends its fields the way Turbo does.
  def submit(form, headers = {})
    fields = form.css("input[name]").to_h { |input| [ input["name"], input["value"] ] }
    post form["action"], params: fields, headers: { "Accept" => "text/vnd.turbo-stream.html, text/html", **headers }
  end

  def with_forgery_protection
    was = ActionController::Base.allow_forgery_protection
    ActionController::Base.allow_forgery_protection = true
    yield
  ensure
    ActionController::Base.allow_forgery_protection = was
  end
end
