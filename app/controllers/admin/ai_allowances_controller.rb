# Sets a household's own monthly AI allowance (Household::AiAllowance): the
# default, an amount in dollars, or unlimited.
class Admin::AiAllowancesController < Admin::BaseController
  def update
    household = Household.find(params[:household_id])
    setting = params[:setting].to_s
    micros = AiLimit.micros_from_dollars(params[:amount]) if setting == "custom"

    Household::AiAllowance.new(household).change!(setting:, micros:, admin: current_user)
    redirect_to admin_household_path(household, anchor: "admin_ai_usage"), notice: "AI allowance saved.", status: :see_other
  rescue ArgumentError, ActiveRecord::RecordInvalid => e
    redirect_to admin_household_path(household, anchor: "admin_ai_usage"), alert: "Allowance not saved: #{e.message}.", status: :see_other
  end
end
