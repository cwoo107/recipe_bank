require "test_helper"

class HouseholdMemberTest < ActiveSupport::TestCase
  setup do
    @bob = household_members(:one)
    @bob.household.update!(todo_time_period: "week", todo_hours_per_week: 6)
  end

  test "to-do time is the household's amount per person unless they have their own" do
    assert_nil @bob.todo_hours_per_week
    assert_equal 360, @bob.todo_minutes_budget

    @bob.update!(todo_hours_per_week: "1.5")
    assert_equal 90, @bob.todo_minutes_per_week
    assert_equal 1.5, @bob.todo_hours_per_week
    assert_equal 90, @bob.todo_minutes_budget
  end

  test "zero hours is no to-do time, and blank goes back to the household's amount" do
    @bob.update!(todo_hours_per_week: "0")
    assert_equal 0, @bob.todo_hours_per_week
    assert_equal 0, @bob.todo_minutes_budget

    @bob.update!(todo_hours_per_week: "")
    assert_nil @bob.reload.todo_minutes_per_week
    assert_equal 360, @bob.todo_minutes_budget
  end

  test "to-do time can't be negative" do
    @bob.todo_hours_per_week = "-1"

    assert_not @bob.valid?
    assert @bob.errors.include?(:todo_minutes_per_week)
  end
end
