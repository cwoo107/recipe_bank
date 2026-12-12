class StaticPagesController < ApplicationController
  skip_before_action :authenticate_user!
  skip_before_action :require_active_subscription!
  layout "marketing"

  def home
    redirect_to dashboard_path if user_signed_in?
  end

  def pricing; end
  def terms; end
  def privacy; end
  def refunds; end
  def meal_planning; end
  def grocery_lists; end
  def recipes; end
  def todos; end
  def calendar; end
  def restock; end
  def chores; end
  def plan_week; end
end
