# The support form's inbox (SupportRequest): open requests first by default,
# filterable by topic. Replies go out by email from the support inbox; this
# is for seeing what came in, with who sent it, and marking it resolved.
class Admin::SupportRequestsController < Admin::BaseController
  PER_PAGE = 50
  STATUSES = { "open" => "Open", "resolved" => "Resolved", "all" => "All" }.freeze

  def index
    @status = params[:status].presence_in(STATUSES.keys) || "open"
    @topic  = params[:topic].presence_in(SupportRequest::TOPICS.keys)

    requests = SupportRequest.includes(:user, :household).newest_first
    requests = requests.unresolved if @status == "open"
    requests = requests.resolved   if @status == "resolved"
    requests = requests.where(topic: @topic) if @topic

    @pagy, @support_requests = pagy(:offset, requests, limit: PER_PAGE)
  end

  def show
    @support_request = SupportRequest.includes(:user, :household, :resolved_by).find(params[:id])
  end
end
