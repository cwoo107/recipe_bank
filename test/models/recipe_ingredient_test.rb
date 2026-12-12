require "test_helper"

class RecipeIngredientTest < ActiveSupport::TestCase
  setup do
    @recipe = users(:one).recipes.create!(title: "Shortbread", visibility: "private", servings: 4)
    @butter = Ingredient.create!(household: households(:one), ingredient: "Butter", family: "dairy")
  end

  def line(**attributes)
    @recipe.recipe_ingredients.create!(ingredient: @butter, unit: "cup", **attributes)
  end

  test "quantities are saved as the nearest kitchen fraction, eighths the smallest" do
    assert_in_delta 1.0 / 3, line(quantity: 0.33).quantity, 1e-9
    assert_in_delta 0.6, line(quantity: 0.6).quantity, 1e-9
    assert_equal 0.375, line(quantity: 0.38).quantity
    assert_equal 1.5, line(quantity: 1.49).quantity
    assert_equal 1.0, line(quantity: 1.05).quantity
    assert_equal 2.0, line(quantity: 2).quantity
    assert_equal 0.125, line(quantity: "0.125").quantity
  end

  test "a tiny positive amount keeps the smallest eighth rather than rounding to nothing" do
    assert_equal 0.125, line(quantity: 0.01).quantity
  end

  test "no amount and zero are left as they are" do
    assert_nil line(quantity: nil).quantity
    assert_equal 0.0, line(quantity: 0).quantity
  end

  test "editing the amount rounds it too" do
    ri = line(quantity: 1)
    ri.update!(quantity: 0.66)

    assert_in_delta 2.0 / 3, ri.reload.quantity, 1e-9
  end

  test "the prep note is trimmed, and a blank one is stored as none" do
    assert_equal "room temperature", line(preparation: "  room   temperature ").preparation
    assert_nil line(preparation: "   ").preparation
  end

  test "the prep note has a length limit" do
    ri = @recipe.recipe_ingredients.build(ingredient: @butter, quantity: 1,
                                          preparation: "x" * (RecipeIngredient::PREPARATION_MAX_LENGTH + 1))

    assert_not ri.valid?
    assert ri.errors.of_kind?(:preparation, :too_long)
  end

  test "common preparations are offered as suggestions" do
    assert_includes RecipeIngredient::PREPARATIONS, "softened"
    assert_includes RecipeIngredient::PREPARATIONS, "diced"
  end
end
