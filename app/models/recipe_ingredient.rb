class RecipeIngredient < ApplicationRecord
  belongs_to :recipe
  belongs_to :ingredient

  # Recipes only draw on their own household's ingredient library, so one
  # household deleting or editing an ingredient can't reach anyone else's
  # recipes. Checked only when the ingredient changes, so lines saved before
  # ingredients were per-household can still have their amounts edited.
  validate :ingredient_in_recipe_household, if: :will_save_change_to_ingredient_id?

  # "Tablespoons", "T", "Tbsp" … are all stored as the picker's "tbsp" (see
  # UnitNormalizer) — whether typed, picked or imported. Older lines are
  # tidied by the ingredients:normalize_units audit.
  before_validation :normalize_unit, if: :will_save_change_to_unit?

  # Amounts are kept as kitchen fractions — halves, thirds, quarters … with
  # an eighth the smallest (KitchenFraction) — however they arrive: typed,
  # imported, copied. A typed 0.33 is saved as a third.
  before_validation :round_quantity, if: :will_save_change_to_quantity?

  # "softened", "diced" — how this recipe wants the ingredient, shown after
  # its name ("1 cup butter, softened"). Free text; only the line carries
  # it, so grocery lists, matching and nutrition still see plain butter.
  before_validation :normalize_preparation, if: :will_save_change_to_preparation?
  PREPARATION_MAX_LENGTH = 80
  validates :preparation, length: { maximum: PREPARATION_MAX_LENGTH }

  # The unit picker shown on the recipe page. Every option here is one
  # Recipe#convert_to_grams can weigh, so the macro maths keeps working
  # whichever the user picks.
  #
  # A blank unit is deliberately allowed — "1 chicken breast" has a quantity
  # but no unit — and is counted as a piece when working out macros.
  UNIT_GROUPS = {
    "Volume" => ["tsp", "tbsp", "fl oz", "cup", "pint", "quart", "ml", "liter"],
    "Weight" => ["oz", "lb", "g", "kg"],
    "Count"  => ["piece", "slice", "clove", "pinch", "dash"]
  }.freeze

  UNITS = UNIT_GROUPS.values.flatten.freeze

  # Offered as suggestions in the "Prep / note" field; anything else can be
  # typed.
  PREPARATIONS = [
    "diced", "chopped", "minced", "sliced", "shredded", "grated", "cubed", "crushed",
    "melted", "softened", "room temperature", "drained", "rinsed", "peeled", "divided"
  ].freeze

  # The nearest kitchen fraction; a positive amount never rounds away to
  # nothing — a pinch is kept as 1/8. Nil (no amount) stays nil.
  def self.round_quantity(value)
    KitchenFraction.nearest(value).to_f unless value.nil?
  end

  private

  def round_quantity
    self.quantity = self.class.round_quantity(quantity)
  end

  def normalize_preparation
    self.preparation = preparation.to_s.squish.presence
  end

  def normalize_unit
    self.unit = UnitNormalizer.call(unit).unit
  end

  def ingredient_in_recipe_household
    return if ingredient.nil? || recipe.nil?
    return if ingredient.household_id.present? && ingredient.household_id == recipe.user&.household&.id

    errors.add(:ingredient, "must be one of your household's ingredients")
  end
end
