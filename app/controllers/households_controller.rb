# Each user has exactly one household, so this is now a singular resource:
# /household instead of /households/:id. No more Household.all or find(params[:id]).
class HouseholdsController < ApplicationController
  # The page holds the billing section, so it stays open (billing-only —
  # see show.html.erb) once a trial has run out.
  skip_before_action :require_active_subscription!, only: :show
  before_action :require_household!,       only: %i[show edit update adjust_servings destroy]
  before_action :set_household,            only: %i[show edit update adjust_servings destroy]
  before_action :require_household_admin!, only: %i[edit update adjust_servings]
  before_action :require_owner!,           only: :destroy
  before_action :set_ai_allowance,         only: %i[show update]

  def show
    @members = @household.people
  end

  def new
    redirect_to household_path and return if current_household

    @household = current_user.build_owned_household
  end

  def create
    redirect_to household_path and return if current_household

    @household = current_user.build_owned_household(household_params)

    if @household.save
      redirect_to household_path, notice: "Household created."
    else
      render :new, status: :unprocessable_entity
    end
  end

  # Settings live on the household page now; keep old links working.
  def edit
    redirect_to household_path(anchor: "household_settings")
  end

  def update
    if @household.update(household_params)
      Todo.broadcast_gantt(@household)
      offer_family_size_adjustment(*@household.saved_change_to_family_size) if @household.saved_change_to_family_size?
      # In the app: reload the household screen in place rather than push a
      # second copy of it.
      native_refresh_or_redirect_to household_path, notice: "Household updated.", status: :see_other
    else
      # Re-render the household page so the settings form shows its errors.
      @members = @household.people
      render :show, status: :unprocessable_entity
    end
  end

  # "Yes" on the family size notice: shift upcoming shared meals' servings.
  def adjust_servings
    change = FamilySizeChange.new(@household, from: params[:from], to: params[:to])
    change.apply!
    native_refresh_or_redirect_to household_path, notice: "Upcoming meals updated for a family of #{change.to}.", status: :see_other
  end

  def destroy
    @household.destroy!
    redirect_to root_path, notice: "Household deleted.", status: :see_other
  end

  private

  # For the household page's "AI allowance" line: admins only, and only when
  # there's an allowance.
  def set_ai_allowance
    return unless @household.admin?(current_user)

    budget = AiBudget.for(household: @household)
    @ai_allowance_used = budget.percent_used
    @ai_allowance_resets_on = budget.resets_at.utc.to_date
  end

  def set_household
    @household = current_household
  end

  def require_owner!
    return if @household.owner?(current_user)

    redirect_to household_path, alert: "Only the account owner can do that."
  end

  def household_params
    params.expect(household: [:family_name, :minutes_per_day, :todo_time_period, :todo_hours_per_week, :week_start_day, :family_size, :time_zone,
                              :mission_statement, planner_sections: []])
  end
end