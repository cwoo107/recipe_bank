require "test_helper"

class WeeklyPlanTest < ActiveSupport::TestCase
  test "current_for finds or creates a plan for the given household and week" do
    household = households(:one)
    week_start = Date.current.beginning_of_week

    assert_difference("WeeklyPlan.count", 1) do
      WeeklyPlan.current_for(household, week_start: week_start)
    end

    assert_no_difference("WeeklyPlan.count") do
      again = WeeklyPlan.current_for(household, week_start: week_start)
      assert_equal week_start, again.week_start
    end
  end

  test "two households can each have their own plan for the same week" do
    week_start = Date.current.beginning_of_week
    plan_one = WeeklyPlan.current_for(households(:one), week_start: week_start)
    plan_two = WeeklyPlan.current_for(households(:two), week_start: week_start)

    refute_equal plan_one, plan_two
  end

  test "section finds or creates a section by key" do
    plan = WeeklyPlan.current_for(households(:one))

    assert_difference("WeeklyPlanSection.count", 1) do
      section = plan.section("meals")
      assert_equal "not_started", section.status
    end

    assert_no_difference("WeeklyPlanSection.count") do
      plan.section("meals")
    end
  end

  test "active_key is the first section that isn't done or skipped" do
    plan = WeeklyPlan.current_for(households(:one))
    assert_equal "mission", plan.active_key # the planner starts with the mission statement

    plan.section("mission").mark!("done", by: users(:one))
    assert_equal "calendar", plan.reload.active_key
  end

  test "active_key falls back to the first section once everything is done or skipped" do
    plan = WeeklyPlan.current_for(households(:one))
    Dashboard.planner_section_keys.each { |k| plan.section(k).mark!("done", by: users(:one)) }

    assert_equal "mission", plan.reload.active_key
  end

  test "next_key_after finds the next incomplete section, skipping ones already done or skipped" do
    plan = WeeklyPlan.current_for(households(:one))
    plan.section("restock").mark!("done", by: users(:one))
    plan.section("groceries").mark!("skipped", by: users(:one))

    assert_equal "chores", plan.reload.next_key_after("meals")
  end

  test "next_key_after returns nil after the last section" do
    plan = WeeklyPlan.current_for(households(:one))
    assert_nil plan.next_key_after("todos")
  end

  test "the planner runs the mission statement, then the calendar, then the dashboard's order" do
    assert_equal %w[mission calendar meals restock groceries chores todos], Dashboard.planner_section_keys
    assert_equal "meals", Dashboard.section_keys.first, "the dashboard cards keep their order"
    assert_not_includes Dashboard.section_keys, "mission", "the mission statement has no dashboard card"
  end

  test "section_status defaults to not_started for a section never touched" do
    plan = WeeklyPlan.current_for(households(:one))
    assert_equal "not_started", plan.section_status("meals")
  end

  test "track_planning_time! banks the gap since the last request" do
    plan = WeeklyPlan.current_for(households(:one))
    plan.start_planning_session!(1.hour.ago)

    plan.track_planning_time!(1.hour.ago + 90.seconds)
    assert_equal 90, plan.planning_seconds
  end

  test "track_planning_time! leaves out gaps longer than IDLE_GAP" do
    plan = WeeklyPlan.current_for(households(:one))
    start = 1.hour.ago
    plan.start_planning_session!(start)

    plan.track_planning_time!(start + WeeklyPlan::IDLE_GAP + 1.second)
    plan.track_planning_time!(start + WeeklyPlan::IDLE_GAP + 61.seconds)
    assert_equal 60, plan.planning_seconds
  end

  test "track_planning_time! stops counting once the week has been finished" do
    plan = WeeklyPlan.current_for(households(:one))
    plan.start_planning_session!(1.minute.ago)
    plan.update!(planning_completed_at: Time.current)

    plan.track_planning_time!
    assert_equal 0, plan.planning_seconds
  end
end
