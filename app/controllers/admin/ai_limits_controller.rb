# Sets the monthly AI limits (AiLimit): the default allowance every
# household gets, and the app-wide ceiling. Dollars in; blank means none.
class Admin::AiLimitsController < Admin::BaseController
  def update
    AiLimit.change!(admin: current_user,
                    default_household_allowance_micros: AiLimit.micros_from_dollars(params[:default_household_allowance]),
                    monthly_ceiling_micros: AiLimit.micros_from_dollars(params[:monthly_ceiling]))

    redirect_to admin_ai_usage_path, notice: "AI limits saved.", status: :see_other
  rescue ArgumentError, ActiveRecord::RecordInvalid => e
    redirect_to admin_ai_usage_path, alert: "Limits not saved: #{e.message}.", status: :see_other
  end
end
