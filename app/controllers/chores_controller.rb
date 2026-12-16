class ChoresController < ApplicationController
  # Limited members can look but not change these (see ApplicationController).
  before_action :require_household_admin!, except: :index
  before_action :set_chore, only: %i[edit update destroy]

  # Manage Chores is now the Chore Chart's Table View.
  def index
    redirect_to weekly_chores_path(view: "table")
  end

  def new
    categories = current_household.chore_categories
    default_category = categories.find_by(id: params[:chore_category_id]) || categories.find_by(name: "Chores") || categories.ordered.first
    @chore = current_household.chores.new(chore_category: default_category)
  end

  def edit
  end

  def create
    @chore = current_household.chores.new(chore_params.except(:default_weekday))

    if @chore.save
      reschedule_from_params
      # In the app the form is a native modal: close it and reload the chart.
      native_refresh_or_redirect_to safe_return_to || weekly_chores_path(view: "table"), notice: "Chore was successfully created."
    else
      render :new, status: :unprocessable_entity
    end
  end

  # Handles both the full edit form (board "view details" dialog, edit page)
  # and the Manage Chores inline editor, which posts inline=1 and gets its
  # row refreshed in place instead of a redirect.
  def update
    saved = @chore.update(chore_params.except(:default_weekday))
    reschedule_from_params if saved
    # A rejected Last done (a future date) shows its error but goes back to
    # the saved date, so Next due isn't worked out from it.
    @chore.restore_attributes([ :last_completed_at ]) unless saved

    if params[:inline].present?
      render :refresh_row, formats: :turbo_stream, status: saved ? :ok : :unprocessable_entity
    elsif saved
      # An edit that started somewhere else (return_to) lands back there
      # rather than on the Table View.
      native_refresh_or_redirect_to safe_return_to || weekly_chores_path(view: "table"), notice: "Chore was successfully updated.", status: :see_other
    else
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    @chore.destroy!
    # Deleted from a Week View card's dialog: back to that week. In the app
    # (from the edit modal or the Table View) close the modal and reload.
    native_refresh_or_redirect_to safe_return_to || weekly_chores_path(view: "table"), notice: "Chore was successfully deleted.", status: :see_other
  end

  # DELETE /chores/destroy_selected — the Table View's checkboxes.
  # Params: { chore_ids: ["1", "4"] }. Back to the table as it was (same
  # sort and filters).
  def destroy_selected
    chores = current_household.chores.where(id: Array(params[:chore_ids]))
    count  = chores.size
    chores.destroy_all

    redirect_back_or_to weekly_chores_path(view: "table"),
                        notice: "#{count} #{'chore'.pluralize(count)} deleted.", status: :see_other
  end

  private

  def set_chore
    @chore = current_household.chores.find(params[:id])
  end

  def chore_params
    permitted = scoped_assignee_params(params.require(:chore).permit(:name, :description, :frequency, :assignee_id, :chore_category_id, :default_weekday, :last_completed_at))
    # Only this household's categories — anything else is quietly dropped
    # rather than surfacing another household's record.
    if permitted[:chore_category_id].present? && !current_household.chore_categories.exists?(permitted[:chore_category_id])
      permitted.delete(:chore_category_id)
    end
    permitted
  end

  # Picking a day on Manage Chores applies from this week forward, like the
  # board's "going forward" move. Ignored for chores that aren't weekly or
  # biweekly (they don't have a remembered day).
  def reschedule_from_params
    return unless chore_params.key?(:default_weekday) && @chore.recurring?

    weekday = chore_params[:default_weekday].presence&.to_i
    @chore.reschedule_forward!(weekday, from_week: Date.current.beginning_of_week)
  end

  # Only ever redirect to a path within this app — params[:return_to] is
  # user-suppliable, so an absolute/external URL is rejected outright.
  def safe_return_to
    return_to = params[:return_to]
    return nil if return_to.blank?

    uri = URI.parse(return_to) rescue nil
    return nil unless uri && uri.host.nil? && return_to.start_with?("/")

    return_to
  end
end
