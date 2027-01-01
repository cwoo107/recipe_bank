# Hands a to-do to someone in one click, from the highlights on the board and
# in "Plan your week".
class TodoAssignmentsController < ApplicationController
  before_action :authenticate_user!
  before_action :require_household_admin!

  # PATCH /todos/:todo_id/assignment
  # Params: { assignee_id: 3, current_assignee_id: 5, week: "2026-10-26" }
  #
  # current_assignee_id is who had it when the button was drawn (blank for
  # nobody). If that's changed since, it's left alone and the page is redrawn.
  def update
    week  = Date.iso8601(params[:week].to_s).beginning_of_week(current_household.week_start_symbol)
    @todo = current_household.todos.find(params[:todo_id])
    assignee = current_household.household_members.find(params[:assignee_id])
    @todo.with_lock do
      @todo.update!(assignee:) if @todo.assignee_id.to_s == params[:current_assignee_id].to_s
    end
    Todo.broadcast_gantt(current_household)

    respond_to do |format|
      # The to-do's card, highlights and chart on the board, or the whole step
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
