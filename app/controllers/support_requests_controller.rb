# The Help & support form (/support): questions, billing problems, bug
# reports and feature requests, from anyone. Each one is saved
# (SupportRequest) and emailed to the support inbox with Reply-To set to the
# sender, so we answer by email.
#
# Open to everyone: signed out, signed in but still naming a household
# (/welcome), or locked out by a lapsed plan — which is exactly when people
# need to reach us. Staff viewing the app as someone (Impersonation) can see
# the form but can't send it: posts are refused while impersonating.
class SupportRequestsController < ApplicationController
  # A hidden field only bots fill in (signed-out form only). A request with
  # it filled is thanked and thrown away: no record, no email.
  HONEYPOT = :website

  skip_before_action :authenticate_user!
  skip_before_action :require_household_name!
  skip_before_action :require_active_subscription!

  layout -> { user_signed_in? ? "application" : "marketing" }

  # Stricter for visitors (counted by IP, in the cache only — never stored)
  # than for signed-in accounts.
  rate_limit to: 3, within: 15.minutes, only: :create, name: "visitor",
             unless: :user_signed_in?, with: :too_many_requests
  rate_limit to: 10, within: 1.hour, only: :create, name: "account",
             by: -> { current_user.id }, if: :user_signed_in?, with: :too_many_requests

  def new
    @support_request = SupportRequest.new(
      topic: params[:topic].presence_in(SupportRequest::TOPICS.keys),
      page_path: SupportRequest.path_from_referer(request.referer, host: request.host)
    )
  end

  def create
    @support_request = build_support_request
    return confirm_sent(@support_request.email) if honeypot_filled?

    if @support_request.save
      SupportMailer.new_request(@support_request).deliver_later
      confirm_sent(@support_request.email)
    else
      render :new, status: :unprocessable_entity
    end
  end

  # "Your message was sent" — with the address replies will go to, carried
  # over from create in the flash.
  def sent
    @email = flash[:support_request_email]
  end

  private

  # Who it's from comes from the session, never the form: a signed-in
  # person's account email, user and household.
  def build_support_request
    request_params = params.expect(support_request: %i[topic subject message what_they_were_doing what_they_expected page_path email])

    SupportRequest.new(request_params.except(:email)) do |support_request|
      support_request.email      = user_signed_in? ? current_user.email : request_params[:email].to_s
      support_request.user       = current_user
      support_request.household  = current_household
      support_request.user_agent = request.user_agent
      support_request.source     = native_app? ? "native" : "web"
    end
  end

  def honeypot_filled?
    !user_signed_in? && params[HONEYPOT].present?
  end

  def confirm_sent(email)
    flash[:support_request_email] = email
    redirect_to sent_support_requests_path, status: :see_other
  end

  def too_many_requests
    redirect_to new_support_request_path, status: :see_other,
                alert: "That's a lot of messages in a short time — please wait a few minutes and try again, or email #{MarketingHelper::SUPPORT_EMAIL}."
  end
end
