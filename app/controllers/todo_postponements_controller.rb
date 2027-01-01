# Takes the highlighted to-dos that put someone, or everyone, over back off
# the week, in one click, from the board and "Plan your week".
class TodoPostponementsController < ApplicationController
  before_action :authenticate_user!
  before_action :require_household_admin!

  # POST /todo_postponement
  # Params: { todo_ids: ["3", "8"], member_id: 5, week: "2026-10-26" }
  #
  # member_id is who's over (blank for everyone) and todo_ids is what the list
  # showed for them. Only the ones that are still postponable move, so a page
  # that's out of date just gets redrawn.
  def create
    week   = Date.iso8601(params[:week].to_s).beginning_of_week(current_household.week_start_symbol)
    todos  = current_household.todos.find(Array(params[:todo_ids]))
    member = current_household.household_members.find(params[:member_id]) if params[:member_id].present?
    TodoBudget.new(current_household, week).postpone!(todos, member)
    Todo.broadcast_gantt(current_household)

    respond_to do |format|
      # The two columns, highlights and chart on the board, or the whole step
      # in "Plan your week".
      format.turbo_stream do
        @section = Dashboard::TodosSection.new(household: current_household, week_start: week,
                                               weekly_plan: current_household.weekly_plans.find_or_initialize_by(week_start: week))
        @budget  = @section.budget
      end
      format.html { redirect_back_or_to todos_path, status: :see_other }
    end
  rescue Date::Error
    head :bad_request
  end
end
