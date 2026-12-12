# Marking a support request resolved (create) or reopening it (destroy).
# The request records who resolved it and when.
class Admin::SupportRequestResolutionsController < Admin::BaseController
  before_action :set_support_request

  def create
    @support_request.resolve!(by: current_user)
    redirect_to admin_support_request_path(@support_request), notice: "Marked resolved.", status: :see_other
  end

  def destroy
    @support_request.reopen!
    redirect_to admin_support_request_path(@support_request), notice: "Reopened.", status: :see_other
  end

  private

  def set_support_request
    @support_request = SupportRequest.find(params[:support_request_id])
  end
end
