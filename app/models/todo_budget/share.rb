# An amount of to-do time for a week and what's planned into it: one member's,
# or (with no `who`) time that isn't any one person's.
class TodoBudget::Share
  attr_reader :who, :budget_minutes, :planned_minutes

  def initialize(budget_minutes:, planned_minutes:, who: nil)
    @who             = who
    @budget_minutes  = budget_minutes
    @planned_minutes = planned_minutes
  end

  # Negative when more is planned than there's time for.
  def remaining_minutes = budget_minutes - planned_minutes

  def over? = planned_minutes > budget_minutes

  # "45m / 1h"
  def used_label = "#{amount(planned_minutes)} / #{amount(budget_minutes)}"

  # "15m left" or "30m over"
  def left_label = "#{amount(remaining_minutes.abs)} #{over? ? 'over' : 'left'}"

  private

  def amount(minutes) = minutes.zero? ? "0m" : Todo.humanize_minutes(minutes)
end
