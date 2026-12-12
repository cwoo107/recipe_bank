# An amount as a cook would read it off a recipe: a whole number plus the
# simplest fraction that fits — halves, thirds, quarters … down to eighths,
# the smallest measure kept. 0.33 is ⅓, 1.5 is 1 ½, 0.4 is ⅖; nothing finer
# than an eighth, and a positive amount never rounds away to nothing.
#
#   KitchenFraction.nearest(0.33).to_f  # => 0.3333333333333333
#   KitchenFraction.nearest(1.5).to_s   # => "1 ½"
#
# serving_scaler_controller.js does the same sums for scaled amounts — keep
# the two in step.
class KitchenFraction
  LARGEST_DENOMINATOR = 8
  SMALLEST = Rational(1, LARGEST_DENOMINATOR)

  # Every part-of-one on offer, 0 and 1 included. Simplest first, so when an
  # amount sits exactly between two the simpler fraction wins.
  PARTS = (1..LARGEST_DENOMINATOR)
            .flat_map { |denominator| (0..denominator).map { |numerator| Rational(numerator, denominator) } }
            .uniq.sort_by(&:denominator).freeze

  GLYPHS = {
    Rational(1, 2) => "½", Rational(1, 3) => "⅓", Rational(2, 3) => "⅔", Rational(1, 4) => "¼",
    Rational(3, 4) => "¾", Rational(1, 5) => "⅕", Rational(2, 5) => "⅖", Rational(3, 5) => "⅗",
    Rational(4, 5) => "⅘", Rational(1, 6) => "⅙", Rational(5, 6) => "⅚", Rational(1, 7) => "⅐",
    Rational(1, 8) => "⅛", Rational(3, 8) => "⅜", Rational(5, 8) => "⅝", Rational(7, 8) => "⅞"
  }.freeze

  attr_reader :amount

  def self.nearest(value)
    value = value.to_f
    whole = value.floor
    part  = PARTS.min_by { |candidate| (candidate - (value - whole)).abs }
    amount = whole + part

    new(value.positive? ? [ amount, SMALLEST ].max : amount)
  end

  def initialize(amount)
    @amount = amount.to_r
  end

  def to_f = amount.to_f

  # Whether value is this amount, give or take what's lost writing a
  # fraction as a decimal (0.33 for a third).
  def close_to?(value) = (value.to_f - to_f).abs < 0.005

  # "2", "⅓", "1 ½" — and "2/7" for the sevenths with no single character.
  def to_s
    whole = amount.floor
    part  = amount - whole
    return whole.to_s if part.zero?

    part_text = GLYPHS.fetch(part) { "#{part.numerator}/#{part.denominator}" }
    whole.zero? ? part_text : "#{whole} #{part_text}"
  end
end
