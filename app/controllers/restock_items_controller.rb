class RestockItemsController < ApplicationController
  before_action :authenticate_user!
  # Limited members can look but not change these (see ApplicationController).
  before_action :require_household_admin!, except: :index
  before_action :set_restock_item, only: %i[edit update destroy mark_stocked mark_restock]

  # ?stale=1 narrows the checklist to the items not restocked in a long time
  # (RestockItem::STALE_AFTER), linked from the summary line at the top.
  def index
    @categories = current_household.restock_categories.ordered
    @stale_count = current_household.restock_items.stale.count

    if params[:stale].present?
      @stale_items = current_household.restock_items.stale.ordered.includes(:stores).group_by(&:restock_category_id)
      @categories = @categories.where(id: @stale_items.keys)
    end
  end

  def new
    @restock_item = current_household.restock_items.new(restock_category_id: params[:restock_category_id] || current_household.restock_categories.ordered.first&.id)
  end

  def create
    @restock_item = current_household.restock_items.new(restock_item_params)
    @restock_item.user = current_user

    if @restock_item.save
      respond_to do |format|
        # The web dialogs update the checklist in place; the app's form is a
        # native modal that has to close (see NativeNavigation).
        format.turbo_stream unless native_app?
        format.html { native_refresh_or_redirect_to restock_items_path }
      end
    else
      render :new, status: :unprocessable_entity
    end
  end

  def edit; end

  def update
    if @restock_item.update(restock_item_params)
      respond_to do |format|
        format.turbo_stream unless native_app?
        format.html { native_refresh_or_redirect_to restock_items_path }
      end
    else
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    @restock_item.destroy

    # Deleted from the web dialog, the card goes in place; in the app, from
    # the edit modal, which closes onto the reloaded checklist.
    respond_to do |format|
      format.turbo_stream { render turbo_stream: turbo_stream.remove("restock_item_#{@restock_item.id}") } unless native_app?
      format.html { native_refresh_or_redirect_to restock_items_path }
    end
  end

  # POST /restock_items/reorder
  # Params: { restock_category_id: "3", order: ["1","4","2"] }
  def reorder
    restock_category_id = params[:restock_category_id]
    return head :bad_request unless current_household.restock_categories.exists?(id: restock_category_id)

    Array(params[:order]).each_with_index do |id, index|
      current_household.restock_items
                  .where(restock_category_id: restock_category_id, id: id)
                  .update_all(position: index + 1)
    end

    head :ok
  end

  # POST /restock_items/:id/move
  # Params: { restock_category_id: "5", position: 2 }
  def move
    set_restock_item
    new_restock_category_id = params[:restock_category_id]
    return head :bad_request unless current_household.restock_categories.exists?(id: new_restock_category_id)

    @restock_item.move_to_list!(new_restock_category_id, params[:position])

    head :ok
  end

  # Ticked off the shopping list means bought: that dates last_restocked.
  # The row keeps the date it replaced so unticking can put it back.
  def mark_stocked
    @previous_restocked = @restock_item.last_restocked
    @restock_item.mark_stocked!(restocked: shopping_list_context?)
    sync_grocery_lines(checked: true) if shopping_list_context?
    finish_check_in
  end

  def mark_restock
    if shopping_list_context? && params.key?(:previous_restocked)
      @restock_item.mark_restock!(last_restocked: (Date.iso8601(params[:previous_restocked]) rescue nil))
    else
      @restock_item.mark_restock!
    end
    sync_grocery_lines(checked: false) if shopping_list_context?
    finish_check_in
  end

  private

  # Stocked / Restock re-render the card (or shopping-list row) in place —
  # except from the app's edit modal (context "modal", restock_items/_form),
  # which closes onto the reloaded checklist.
  def finish_check_in
    respond_to do |format|
      format.turbo_stream { render shopping_list_context? ? :shopping_item : :update } unless params[:context] == "modal"
      format.html { native_refresh_or_redirect_to restock_items_path }
    end
  end

  # Checking items off the restock shopping list (grocery list page) reuses
  # these actions but re-renders the shopping row instead of the checklist card.
  def shopping_list_context?
    params[:context] == "shopping"
  end

  # Ticking (or unticking) an item on the shopping list does the same to the
  # week's grocery lines linked to it (RestockItemIngredient). @grocery_lines
  # are all of them, for the row's "also on grocery list"; @synced_grocery_lines
  # the ones that changed, re-rendered on the Groceries tab.
  def sync_grocery_lines(checked:)
    @week = (Date.iso8601(params[:date].to_s) rescue Time.zone.today).beginning_of_week
    lines = @restock_item.grocery_lines(@week)
    changed = lines.where(checked: checked ? [ false, nil ] : true)
    @synced_grocery_lines = changed.to_a
    changed.update_all(checked:, updated_at: Time.current)
    @synced_grocery_lines.each(&:reload)
    @grocery_lines = lines.to_a
  end

  def set_restock_item
    @restock_item = current_household.restock_items.find(params[:id])
  end

  def restock_item_params
    params.require(:restock_item).permit(:name, :brand, :store_names, :restock_category_id, :last_restocked)
  end
end
