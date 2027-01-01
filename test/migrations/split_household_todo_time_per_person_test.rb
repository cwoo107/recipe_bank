require "test_helper"
require Rails.root.join("db/migrate/20261231120100_split_household_todo_time_per_person")

# The data migration that shares households' to-do time out per person.
class SplitHouseholdTodoTimePerPersonTest < ActiveSupport::TestCase
  setup { @household = households(:one) } # Alice and Bob

  def migrate(weekly:, daily:)
    @household.update_columns(todo_minutes_per_week: weekly, minutes_per_day: daily)
    ActiveRecord::Migration.suppress_messages { SplitHouseholdTodoTimePerPerson.new.up }
    @household.reload
    [ @household.todo_minutes_per_week, @household.minutes_per_day ]
  end

  test "totals are divided by the number of members" do
    assert_equal [ 210, 15 ], migrate(weekly: 420, daily: 30)
  end

  test "amounts that don't divide evenly round up to 15 minutes a week and 5 a day" do
    @household.household_members.create!(name: "Sam")

    assert_equal [ 150, 15 ], migrate(weekly: 420, daily: 35)
  end

  test "nobody gets less than 15 minutes a week or 5 a day" do
    assert_equal [ 15, 5 ], migrate(weekly: 1, daily: 1)
  end

  test "a household with no members keeps its amounts" do
    # Bob already has a member row in the Does' household.
    @household = Household.create!(owner: users(:two), family_name: "Empty Nest")
    assert_empty @household.household_members

    assert_equal [ 420, 30 ], migrate(weekly: 420, daily: 30)
  end
end
