# Each household's to-do time is an amount per person. Shares out the totals
# households had set, rounded up so nobody ends up with less than before.
class SplitHouseholdTodoTimePerPerson < ActiveRecord::Migration[8.1]
  class Household < ActiveRecord::Base
    self.table_name = "households"
  end

  class HouseholdMember < ActiveRecord::Base
    self.table_name = "household_members"
  end

  def up
    member_counts = HouseholdMember.group(:household_id).count

    Household.find_each do |household|
      people = member_counts.fetch(household.id, 1)
      household.update_columns(
        todo_minutes_per_week: per_person(household.todo_minutes_per_week, people, step: 15),
        minutes_per_day:       per_person(household.minutes_per_day, people, step: 5)
      )
    end
  end

  # The totals can't be recovered from the rounded per-person amounts.
  def down
  end

  private

  def per_person(minutes, people, step:)
    [ (minutes / (people * step).to_f).ceil * step, step ].max
  end
end
