class RestockCategoriesController < ApplicationController
  before_action :authenticate_user!
  # Limited members can look but not change these (see ApplicationController).
  before_action :require_household_admin!
  before_action :set_restock_category, only: %i[edit update destroy]

  def new
    @restock_category = current_household.restock_categories.new
  end

  def create
    @restock_category = current_household.restock_categories.new(restock_category_params)

    if @restock_category.save
      respond_to do |format|
        # The web dialog adds the list in place; the app's form is a native
        # modal that has to close (see NativeNavigation).
        format.turbo_stream unless native_app?
        format.html { native_refresh_or_redirect_to restock_items_path }
      end
    else
      render :new, status: :unprocessable_entity
    end
  end

  def edit; end

  # POST /restock_categories/reorder — the checklist's cards dragged into a
  # new order (reorder_controller.js). Mirrors ChoreCategoriesController#reorder.
  def reorder
    ids = Array(params[:order]).map(&:to_i)
    categories = current_household.restock_categories.where(id: ids).index_by(&:id)

    RestockCategory.transaction do
      ids.each_with_index do |id, index|
        categories[id]&.update_column(:position, index + 1)
      end
    end

    head :ok
  end

  def update
    if @restock_category.update(restock_category_params)
      respond_to do |format|
        format.turbo_stream unless native_app?
        format.html { native_refresh_or_redirect_to restock_items_path }
      end
    else
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    @restock_category.destroy

    respond_to do |format|
      format.turbo_stream
      format.html { redirect_to restock_items_path }
    end
  end

  private

  def set_restock_category
    @restock_category = current_household.restock_categories.find(params[:id])
  end

  def restock_category_params
    params.require(:restock_category).permit(:name)
  end
end
