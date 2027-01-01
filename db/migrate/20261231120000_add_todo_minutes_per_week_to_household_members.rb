class AddTodoMinutesPerWeekToHouseholdMembers < ActiveRecord::Migration[8.1]
  def change
    # A member's own weekly to-do time; null means the household's per-person amount.
    add_column :household_members, :todo_minutes_per_week, :integer
  end
end
