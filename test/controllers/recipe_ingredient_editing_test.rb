require "test_helper"

# Inline quantity/unit editing from the recipe page's edit mode.
class RecipeIngredientEditingTest < ActionDispatch::IntegrationTest
  setup do
    @user   = users(:one)
    @recipe = @user.recipes.create!(title: "Roast Chicken", visibility: "private", servings: 4)
    @breast = Ingredient.create!(household: households(:one), ingredient: "Chicken breast", family: "protein")
    @line   = @recipe.recipe_ingredients.create!(ingredient: @breast, quantity: 2.0, unit: "lb")

    sign_in @user
  end

  test "edit mode offers a quantity field and a unit picker for each ingredient" do
    get recipe_url(@recipe)

    assert_response :success
    # Both halves ship with the row; edit mode swaps which one is visible.
    assert_select "[data-edit-mode-target=viewOnlyItems] [data-serving-scaler-target=quantity]"
    # The family pill is view-only too, so the amount form gets the width.
    assert_select "td[data-edit-mode-target=viewOnlyItems]", text: "Protein"
    assert_select "input[name=?][value=?]", "recipe_ingredient[quantity]", "2"
    assert_select "select[name=?]", "recipe_ingredient[unit]" do
      assert_select "option[selected][value=?]", "lb"
      assert_select "optgroup[label=?]", "Volume"
      assert_select "optgroup[label=?]", "Weight"
      assert_select "optgroup[label=?]", "Count"
      assert_select "option[value='']" # the unit can be cleared
    end
  end

  test "the picker keeps a legacy free-text unit rather than rewriting it" do
    # Straight to the column: saving normalizes units now (UnitNormalizer),
    # so only lines stored before that can still hold one like this.
    @line.update_column(:unit, "tablespoons")

    get recipe_url(@recipe)

    assert_select "optgroup[label=?]", "Current" do
      assert_select "option[selected][value=?]", "tablespoons"
    end
  end

  test "updating quantity and unit re-renders the row and the macros chart" do
    patch recipe_recipe_ingredient_url(@recipe, @line),
          params: { recipe_ingredient: { quantity: 1.5, unit: "kg" } },
          as: :turbo_stream

    assert_response :success
    @line.reload
    assert_equal 1.5, @line.quantity
    assert_equal "kg", @line.unit

    assert_match "recipe_ingredient_#{@line.id}", response.body
    assert_match "macros_chart", response.body
  end

  test "the amount field steps by eighths without blocking other typed values" do
    get recipe_url(@recipe)

    assert_select "input[name=?][step='0.125']", "recipe_ingredient[quantity]", minimum: 2 # each row and the add form
    assert_select "form[action=?][novalidate]", recipe_recipe_ingredient_path(@recipe, @line)
  end

  test "a typed 0.33 is saved, and shown, as a third" do
    patch recipe_recipe_ingredient_url(@recipe, @line),
          params: { recipe_ingredient: { quantity: "0.33" } },
          as: :turbo_stream

    assert_response :success
    assert_in_delta 1.0 / 3, @line.reload.quantity, 1e-9
    assert_match "⅓", response.body
  end

  test "amounts show as kitchen fractions" do
    @line.update!(quantity: 1.5)

    get recipe_url(@recipe)

    assert_select "[data-serving-scaler-target=quantity][data-base-quantity='1.5']", text: "1 ½"
  end

  test "a prep note can be added with a line, edited, and shows after the name" do
    post recipe_recipe_ingredients_url(@recipe),
         params: { recipe_ingredient: { ingredient_id: @breast.id, quantity: 1, unit: "lb", preparation: " diced " } },
         as: :turbo_stream

    added = @recipe.recipe_ingredients.order(:id).last
    assert_equal "diced", added.preparation

    patch recipe_recipe_ingredient_url(@recipe, added),
          params: { recipe_ingredient: { preparation: "cubed" } },
          as: :turbo_stream
    assert_equal "cubed", added.reload.preparation

    get recipe_url(@recipe)
    assert_select "#recipe_ingredient_#{added.id} td:first-child", text: /Chicken breast, cubed/
    assert_select "input[name=?][value=?][list=?]", "recipe_ingredient[preparation]", "cubed", "recipe_ingredient_preparations"
    assert_select "datalist#recipe_ingredient_preparations option[value=?]", "softened"
  end

  test "the prep note can be cleared" do
    @line.update!(preparation: "sliced")

    patch recipe_recipe_ingredient_url(@recipe, @line),
          params: { recipe_ingredient: { preparation: "" } },
          as: :turbo_stream

    assert_nil @line.reload.preparation
  end

  test "the unit can be cleared for things counted whole" do
    patch recipe_recipe_ingredient_url(@recipe, @line),
          params: { recipe_ingredient: { quantity: 1, unit: "" } },
          as: :turbo_stream

    assert_response :success
    assert_nil @line.reload.unit.presence
  end

  test "an ingredient can be added with no unit at all" do
    assert_difference("RecipeIngredient.count", 1) do
      post recipe_recipe_ingredients_url(@recipe),
           params: { recipe_ingredient: { ingredient_id: @breast.id, quantity: 1, unit: "" } },
           as: :turbo_stream
    end

    assert_response :success
    assert_nil @recipe.recipe_ingredients.order(:id).last.unit.presence
  end

  test "the first ingredient added to an empty recipe actually appears" do
    empty = @user.recipes.create!(title: "Blank", visibility: "private", servings: 2)

    post recipe_recipe_ingredients_url(empty),
         params: { recipe_ingredient: { ingredient_id: @breast.id, quantity: 1, unit: "lb" } },
         as: :turbo_stream

    assert_response :success
    # The <tbody> only exists once there are ingredients, so the whole section
    # is replaced rather than appended to.
    assert_match 'target="recipe_ingredients_section"', response.body
    assert_match "Chicken breast", response.body
    assert_no_match "No ingredients yet", response.body
  end

  test "someone else's recipe can't have its ingredients edited" do
    sign_in users(:three)

    patch recipe_recipe_ingredient_url(@recipe, @line),
          params: { recipe_ingredient: { quantity: 99 } },
          as: :turbo_stream

    assert_response :not_found
    assert_equal 2.0, @line.reload.quantity
  end
end
