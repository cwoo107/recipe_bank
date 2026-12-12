# AI usage by calendar month (UTC): what Claude has cost, by feature and by
# household, against the monthly limits — and the form that sets them
# (Admin::AiLimitsController). Costs are estimates (AiPriceList).
class Admin::AiUsageController < Admin::BaseController
  def show
    @limits = AiLimit.current
    @report = AiUsageReport.new(AiUsageReport.month_start(params[:month]), limits: @limits)
    @page   = [ params[:page].to_i, 1 ].max
    @households, more = @report.households(page: @page)
    @next_page = @page + 1 if more
    @actions = AdminAction.where(action: "ai_limits_changed").includes(:admin, :user, :household)
                          .order(created_at: :desc).limit(10)
  end
end
