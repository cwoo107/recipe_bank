require "test_helper"

# The household's Homemaker Mission Statement: written in Settings, and read
# as the first step of "Plan your week" (Dashboard::MissionSection) — where
# it can also be written or changed (MissionStatementsController).
class MissionStatementsTest < ActionDispatch::IntegrationTest
  PROMPT    = 'Write your Homemaker Mission Statement. Remember "why" you are doing this.'.freeze
  STATEMENT = "To serve and nourish the people in my home, to equip them to be the best versions of themselves.".freeze

  setup do
    @household = households(:one)
    @this_week = Date.current.beginning_of_week
    sign_in users(:one) # alice, admin
  end

  # ── Settings ──

  test "the settings form has the mission statement, with the prompt and example" do
    get household_url

    assert_select "#mission_statement h3", text: "Homemaker Mission Statement"
    assert_includes response.body, PROMPT
    assert_select "textarea[name='household[mission_statement]'][placeholder=?]", "e.g. #{STATEMENT}"
  end

  test "an admin saves it with the rest of the settings" do
    patch household_url, params: { household: { mission_statement: "  #{STATEMENT}  " } }

    assert_redirected_to household_url
    assert_equal STATEMENT, @household.reload.mission_statement
  end

  test "a statement that's too long isn't saved" do
    patch household_url, params: { household: { mission_statement: "a" * (Household::MISSION_STATEMENT_MAX_LENGTH + 1) } }

    assert_response :unprocessable_entity
    assert_nil @household.reload.mission_statement
  end

  test "limited members can read it but not change it" do
    @household.update!(mission_statement: STATEMENT)
    sign_in users(:two) # bob, limited

    get household_url
    assert_select "#mission_statement p", text: STATEMENT
    assert_select "textarea[name='household[mission_statement]']", 0

    patch household_url, params: { household: { mission_statement: "Mine now" } }
    patch mission_statement_url, params: { household: { mission_statement: "Mine now" } }
    assert_equal STATEMENT, @household.reload.mission_statement
  end

  # ── Plan your week ──

  test "the mission statement is the planner's first step" do
    get plan_week_url
    assert_redirected_to plan_week_step_url(section: "mission", week: @this_week)

    follow_redirect!
    assert_select "nav[aria-label=Progress] li:first-child a[href=?]", plan_week_step_path(section: "mission", week: @this_week)
  end

  test "the step shows the household's statement to read, with an Edit and a way to mark it read" do
    @household.update!(mission_statement: STATEMENT)

    get plan_week_step_url(section: "mission", week: @this_week)

    assert_select "blockquote#mission_statement", text: STATEMENT
    assert_select "details summary", text: /Edit/
    assert_select "details form[action=?] textarea", mission_statement_path
    assert_select "form[action=?] input[name=status][value=done]", plan_week_step_path(section: "mission", week: @this_week)
  end

  test "with no statement yet, the step asks for one" do
    get plan_week_step_url(section: "mission", week: @this_week)

    assert_includes response.body, PROMPT
    assert_select "blockquote#mission_statement", 0
    assert_select "form[action=?] textarea[name='household[mission_statement]']", mission_statement_path
  end

  test "it can be written on the step, which then shows it" do
    step = plan_week_step_url(section: "mission", week: @this_week)

    patch mission_statement_url, params: { household: { mission_statement: STATEMENT } }, headers: { "HTTP_REFERER" => step }

    assert_redirected_to step
    assert_equal STATEMENT, @household.reload.mission_statement
    follow_redirect!
    assert_select "blockquote#mission_statement", text: STATEMENT
  end

  test "a statement that's too long isn't saved from the step either" do
    step = plan_week_step_url(section: "mission", week: @this_week)

    patch mission_statement_url, params: { household: { mission_statement: "a" * (Household::MISSION_STATEMENT_MAX_LENGTH + 1) } },
                                 headers: { "HTTP_REFERER" => step }

    assert_redirected_to step
    assert_match "too long", flash[:alert]
    assert_nil @household.reload.mission_statement
  end

  test "marking it read moves on to the calendar" do
    @household.update!(mission_statement: STATEMENT)

    patch plan_week_step_url(section: "mission", week: @this_week), params: { status: "done" }

    assert_redirected_to plan_week_step_url(section: "calendar", week: @this_week)
    assert WeeklyPlan.current_for(@household, week_start: @this_week).section("mission").done?
  end

  test "it can be left out of the planner like any other step" do
    get household_url
    assert_select "input[type=checkbox][name='household[planner_sections][]'][value=mission][checked]"
    assert_select "label[for=household_planner_sections_mission]", text: "Mission statement"

    patch household_url, params: { household: { planner_sections: [ "" ] + (Dashboard.planner_section_keys - %w[mission]) } }
    assert_equal %w[mission], @household.reload.excluded_planner_sections

    get plan_week_url
    assert_redirected_to plan_week_step_url(section: "calendar", week: @this_week)
  end

  # ── The dashboard ──

  test "it has no dashboard card" do
    get dashboard_url

    assert_response :success
    assert_select "section[aria-labelledby=section-mission-heading]", 0
    assert_select "section[aria-labelledby=section-calendar-heading]"
  end
end
