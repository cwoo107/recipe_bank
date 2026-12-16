class CollectionsController < ApplicationController
  include ActionView::RecordIdentifier
  before_action :set_collection, only: %i[show edit update destroy add_recipe_dropdown]
  before_action :require_ownership!, only: %i[edit update destroy]

  def index
    @collections = current_user.collections.includes(:recipes).order(created_at: :desc)
  end

  def show
    # Allow viewing public collections from other users
    @collection = Collection.visible_to(current_user).find(params[:id])
    @recipes = @collection.recipes.includes(:tags, :recipe_ingredients, :user_favorites)
  end

  def new
    @collection = current_user.collections.build
  end

  def edit
  end

  def create
    @collection = current_user.collections.build(collection_params)

    if @collection.save
      redirect_to @collection, notice: "Collection created."
    else
      render :new, status: :unprocessable_entity
    end
  end

  def update
    if @collection.update(collection_params)
      # In the app the edit form is a native modal: close it and reload the
      # screen underneath.
      native_refresh_or_redirect_to @collection, notice: "Collection updated.", status: :see_other
    else
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    collection_dom_id = ActionView::RecordIdentifier.dom_id(@collection)
    # Deleted from its own screen in the app: pop back to the list rather
    # than strip a card from a list that isn't there.
    leave_its_screen = native_app? && requested_from?(collection_path(@collection))
    @collection.destroy!

    respond_to do |format|
      format.turbo_stream do
        render turbo_stream: [
          turbo_stream.remove(collection_dom_id),
          turbo_stream.prepend("flash", partial: "shared/flash", locals: { notice: "Collection deleted." })
        ]
      end unless leave_its_screen
      format.html do
        if leave_its_screen
          native_recede_or_redirect_to collections_path, notice: "Collection deleted.", status: :see_other
        else
          redirect_to collections_path, notice: "Collection deleted.", status: :see_other
        end
      end
    end
  end

  # Renders the dropdown Turbo Frame for adding a specific recipe to collections
  def add_recipe_dropdown
    @recipe = Recipe.find(params[:recipe_id])
    @user_collections = current_user.collections.order(:title)
    @recipe_collection_ids = @recipe.collection_recipes
                                    .where(collection: @user_collections)
                                    .pluck(:collection_id)
    render partial: "collections/add_recipe_dropdown",
           locals: { collection: @collection, recipe: @recipe,
                     user_collections: @user_collections,
                     recipe_collection_ids: @recipe_collection_ids }
  end

  private

  # Whether the request came from the page at +path+ (its Referer).
  def requested_from?(path)
    URI(request.referer.to_s).path == path
  rescue URI::InvalidURIError
    false
  end

  def set_collection
    @collection = Collection.find(params[:id])
  end

  def require_ownership!
    unless @collection.owned_by?(current_user)
      redirect_to collections_path, alert: "You can only modify your own collections."
    end
  end

  def collection_params
    params.expect(collection: [:title, :public])
  end
end