require "test_helper"

class RecipeIngredientsHelperTest < ActionView::TestCase
  test "amounts read as kitchen fractions, the simplest that fits" do
    assert_equal "⅛", display_quantity(0.125)
    assert_equal "1 ½", display_quantity(1.5)
    assert_equal "2 ⅞", display_quantity(2.875)
    assert_equal "3", display_quantity(3.0)
    assert_equal "⅓", display_quantity(1.0 / 3)
    assert_equal "1 ⅔", display_quantity(5.0 / 3)
    assert_equal "⅕", display_quantity(0.2)
    assert_equal "⅙", display_quantity(1.0 / 6)
    assert_equal "2/7", display_quantity(2.0 / 7)
  end

  test "a third typed as 0.33 before amounts were rounded still reads as a third" do
    assert_equal "⅓", display_quantity(0.33)
    assert_equal "⅔", display_quantity(0.67)
  end

  test "amounts that aren't a kitchen fraction keep two decimals instead of float noise" do
    assert_equal "0.07", display_quantity(0.1 * 0.7)
    assert_equal "0.45", display_quantity(0.45)
  end

  test "the amount field shows a third without the float's tail" do
    assert_equal "0.333", quantity_field_value(1.0 / 3)
    assert_equal "1.5", quantity_field_value(1.5)
    assert_equal "2", quantity_field_value(2.0)
    assert_nil quantity_field_value(nil)
  end

  test "no amount shows nothing" do
    assert_equal "", display_quantity(nil)
  end

  test "with a unit" do
    assert_equal "⅜ tbsp", display_quantity_with_unit(0.375, "tbsp")
    assert_equal "2", display_quantity_with_unit(2.0, nil)
  end
end
