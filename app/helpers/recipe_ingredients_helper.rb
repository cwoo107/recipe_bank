module RecipeIngredientsHelper
  UNIT_ABBREVIATIONS = {
    'tablespoon' => 'tbsp',
    'tablespoons' => 'tbsp',
    'teaspoon' => 'tsp',
    'teaspoons' => 'tsp',
    'cup' => 'cup',
    'cups' => 'cups',
    'ounce' => 'oz',
    'ounces' => 'oz',
    'pound' => 'lb',
    'pounds' => 'lbs',
    'gram' => 'g',
    'grams' => 'g',
    'kilogram' => 'kg',
    'kilograms' => 'kg',
    'milliliter' => 'ml',
    'milliliters' => 'ml',
    'liter' => 'l',
    'liters' => 'l',
    'pint' => 'pt',
    'pints' => 'pts',
    'quart' => 'qt',
    'quarts' => 'qts',
    'gallon' => 'gal',
    'gallons' => 'gals',
    'pinch' => 'pinch',
    'dash' => 'dash',
    'clove' => 'clove',
    'cloves' => 'cloves',
    'slice' => 'slice',
    'slices' => 'slices',
    'piece' => 'piece',
    'pieces' => 'pieces'
  }.freeze

  # Grouped options for the unit picker. Whatever the row already stores is
  # kept as its own option when it isn't one of the canonical units — older
  # free-text units ("tablespoons") must not be silently rewritten just
  # because someone opened the row in edit mode.
  def unit_options_for_select(current)
    groups = RecipeIngredient::UNIT_GROUPS.transform_values { |units| units.map { |u| [u, u] } }

    if current.present? && RecipeIngredient::UNITS.exclude?(current)
      groups = { "Current" => [[current, current]] }.merge(groups)
    end

    grouped_options_for_select(groups, current)
  end

  # Suggestions for the "Prep / note" fields (RecipeIngredient::PREPARATIONS);
  # a <datalist> offers them without limiting what can be typed. Point a
  # field at it with list: id.
  def preparation_datalist(id = "recipe_ingredient_preparations")
    tag.datalist(id:) do
      safe_join(RecipeIngredient::PREPARATIONS.map { |preparation| tag.option(value: preparation) })
    end
  end

  def display_unit(unit)
    return '' if unit.blank?

    normalized = unit.to_s.downcase.strip
    UNIT_ABBREVIATIONS[normalized] || unit
  end

  # Amounts are saved as kitchen fractions (RecipeIngredient.round_quantity),
  # so they read as them — "1 ½", "⅓", "⅛" — the same way the serving scaler
  # (serving_scaler_controller.js) shows them scaled. Anything that isn't
  # one (lines saved before rounding, or multiplied through a component)
  # shows as a plain number to two places rather than being passed off as a
  # fraction it isn't.
  def display_quantity(quantity)
    return "" if quantity.blank?

    fraction = KitchenFraction.nearest(quantity)
    return fraction.to_s if fraction.close_to?(quantity)

    rounded = quantity.to_f.round(2)
    rounded == rounded.to_i ? rounded.to_i.to_s : rounded.to_s
  end

  # An amount for a number field: a third as 0.333 rather than
  # 0.3333333333333333 (it saves back as the same third).
  def quantity_field_value(quantity)
    number_with_precision(quantity, precision: 3, strip_insignificant_zeros: true)
  end

  def display_quantity_with_unit(quantity, unit)
    return '' if quantity.blank?

    formatted_quantity = display_quantity(quantity)
    unit_display = display_unit(unit)

    if unit_display.present?
      "#{formatted_quantity} #{unit_display}"
    else
      formatted_quantity
    end
  end
end
