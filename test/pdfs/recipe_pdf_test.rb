require "test_helper"

# How a recipe's ingredient lines are set in the printed recipe (and, through
# PdfBasics, the recipe book and week plan).
class RecipePdfTest < ActiveSupport::TestCase
  setup do
    @recipe = users(:one).recipes.create!(title: "Shortbread", visibility: "private", servings: 4)
    butter  = Ingredient.create!(household: households(:one), ingredient: "Butter", family: "dairy")
    sugar   = Ingredient.create!(household: households(:one), ingredient: "Sugar", family: "pantry")
    @recipe.recipe_ingredients.create!(ingredient: butter, quantity: 1.5, unit: "cup", preparation: "softened")
    @recipe.recipe_ingredients.create!(ingredient: sugar, quantity: 0.125, unit: "cup", optional: true)
  end

  test "ingredient lines read as kitchen fractions with the prep note after the name" do
    pdf   = RecipePdf.new(recipe: @recipe)
    lines = []
    pdf.define_singleton_method(:text) { |string, **| lines << string }

    pdf.send(:recipe_ingredients_and_steps, @recipe)

    assert_includes lines, "• 1 ½ cup Butter, softened"
    assert_includes lines, "• ⅛ cup Sugar (optional)"
  end

  test "the fractions render in the PDF's own font" do
    assert RecipePdf.new(recipe: @recipe).render.start_with?("%PDF")
  end
end
