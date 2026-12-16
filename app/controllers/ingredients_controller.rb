class IngredientsController < ApplicationController
  INGREDIENTS_PER_PAGE = 50
  RECIPES_PER_PAGE     = 10 # the "Used in Recipes" list on an ingredient

  before_action :set_ingredient, only: %i[show edit update destroy]
  before_action :require_edit_permission!, only: %i[edit update destroy]

  def index
    @ingredients = current_household.ingredients.includes(:nutrition_fact)

    if params[:filter].present?
      @ingredients = @ingredients.where(family: params[:filter])
    end

    if params[:query].present?
      # The name or any of its tags. LOWER on both sides: Postgres's LIKE
      # (production) is case-sensitive. Tags go through a subquery rather
      # than a join, so an ingredient with two matching tags isn't listed twice.
      pattern = "%#{Ingredient.sanitize_sql_like(params[:query].to_s.strip.downcase)}%"
      tagged  = IngredientTag.joins(:tag).where("LOWER(tags.tag) LIKE ?", pattern).select(:ingredient_id)
      @ingredients = @ingredients.where("LOWER(ingredients.ingredient) LIKE ?", pattern).or(@ingredients.where(id: tagged))
    end

    @ingredients = apply_sort(@ingredients)
    @pagy, @ingredients = pagy(:offset, @ingredients, limit: INGREDIENTS_PER_PAGE)
  end

  # "Used in Recipes" comes a page at a time, by recipe title.
  def show
    @pagy, @recipe_lines = pagy(:offset, @ingredient.recipe_ingredients.joins(:recipe).includes(:recipe).order("recipes.title"),
                                limit: RECIPES_PER_PAGE)
  end

  def new
    @ingredient = Ingredient.new
    @recipe     = recipe_from_params

    # Coming from a recipe, the form also collects the line for that recipe.
    @recipe_ingredient = @recipe.recipe_ingredients.build if @recipe
  end

  def edit
  end

  def create
    @ingredient = Ingredient.new(ingredient_params)
    @ingredient.created_by = current_user
    @ingredient.household  = current_household
    @recipe = recipe_from_params

    # Adding to a recipe is editing the recipe — admin-only.
    return deny_access unless @recipe.nil? || household_admin?
    return create_and_add_to_recipe if @recipe

    if @ingredient.save
      enrich_later(@ingredient)

      respond_to do |format|
        # Not for the app, whose new-ingredient form is a native modal: the
        # redirect closes it and opens the new ingredient behind it.
        format.turbo_stream do
          render turbo_stream: [turbo_stream.replace("new_ingredient", partial: "recipes/new_ingredient")]
        end unless native_app?
        format.html { redirect_to @ingredient, notice: "Ingredient was successfully created." }
      end
    else
      render :new, status: :unprocessable_entity
    end
  end

  def update
    if @ingredient.update(ingredient_params)
      # In the app the edit form is a native modal: close it and reload the
      # screen underneath.
      native_refresh_or_redirect_to @ingredient, notice: "Ingredient was successfully updated.", status: :see_other
    else
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    ingredient_dom_id = "ingredient_#{@ingredient.id}"
    on_its_page = requested_from?(ingredient_path(@ingredient))
    @ingredient.destroy!

    respond_to do |format|
      # The app's list and ingredient page aren't frames in another page, so
      # it takes the HTML branch: back to the list from the ingredient's own
      # screen, otherwise reload the list. The website redirects as before.
      format.turbo_stream do
        render turbo_stream: [
          turbo_stream.remove(ingredient_dom_id),
          turbo_stream.replace("ingredient", "<turbo-frame id='ingredient'></turbo-frame>"),
          turbo_stream.prepend("flash", partial: "shared/flash", locals: { notice: "Ingredient deleted." })
        ]
      end unless native_app?
      format.html do
        notice = "Ingredient was successfully deleted."
        if on_its_page
          native_recede_or_redirect_to ingredients_path, notice:, status: :see_other
        else
          native_refresh_or_redirect_to ingredients_path, notice:, status: :see_other
        end
      end
    end
  end

  private

  # Whether the request came from the page at +path+ (its Referer).
  def requested_from?(path)
    URI(request.referer.to_s).path == path
  rescue URI::InvalidURIError
    false
  end

  # "Create and add Ingredient": the ingredient and its line on the recipe are
  # saved together, then the slow parts (cost, serving size, nutrition) are
  # estimated in the background so the user isn't left waiting on the AI.
  def create_and_add_to_recipe
    @recipe_ingredient = @recipe.recipe_ingredients.build(
      recipe_ingredient_params.merge(ingredient: @ingredient)
    )

    saved = ActiveRecord::Base.transaction do
      @ingredient.save && @recipe_ingredient.save
    rescue ActiveRecord::RecordInvalid
      false
    end

    unless saved
      return render :new, status: :unprocessable_entity
    end

    enrich_later(@ingredient)

    respond_to do |format|
      # Submitted from the recipe page, where this form was loaded into the
      # "new_ingredient" frame: stream the new line in and hand the frame back
      # to the ingredient picker, rather than navigating away.
      # Submitted from the app's native modal (a whole-page submit, not a
      # frame) there's no recipe page to stream into: close the modal and
      # reload the recipe underneath instead.
      format.turbo_stream do
        render turbo_stream: [
          turbo_stream.replace("recipe_ingredients_section",
                               partial: "recipes/recipe_ingredients", locals: { recipe: @recipe }),
          turbo_stream.replace("new_ingredient", partial: "recipes/new_ingredient"),
          turbo_stream.replace("macros_chart",
                               partial: "recipes/macros_chart", locals: { recipe: @recipe })
        ]
      end unless native_app? && !turbo_frame_request?
      format.html do
        native_refresh_or_redirect_to @recipe,
                                      notice: "Added #{@ingredient.ingredient}. We're estimating its cost and nutrition now."
      end
    end
  end

  # Only the owner can add ingredients to a recipe, matching what the recipe
  # page actually offers.
  def recipe_from_params
    return nil if params[:recipe_id].blank?

    current_user.recipes.find(params[:recipe_id])
  end

  def recipe_ingredient_params
    return {} if params[:recipe_ingredient].blank?

    params.expect(recipe_ingredient: [ :quantity, :unit, :preparation ])
  end

  def enrich_later(ingredient)
    IngredientEnrichmentJob.perform_later(ingredient.id)
  end

  def set_ingredient
    @ingredient = Ingredient.find(params.expect(:id))
  end

  def require_edit_permission!
    require_ingredient_ownership!(@ingredient)
  end

  def apply_sort(scope)
    direction = params[:direction] == 'desc' ? :desc : :asc
    case params[:sort]
    when 'ingredient' then scope.order(ingredient: direction)
    when 'brand'      then scope.order(brand: direction)
    when 'family'     then scope.order(family: direction)
    when 'organic'    then scope.order(organic: direction)
    else scope.order(favorite: :desc, ingredient: :asc)
    end
  end

  def ingredient_params
    params.expect(ingredient: [:ingredient, :brand, :family, :organic, :favorite, :unit_price, :unit_servings])
  end
end