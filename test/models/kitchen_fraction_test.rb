require "test_helper"

class KitchenFractionTest < ActiveSupport::TestCase
  def nearest(value) = KitchenFraction.nearest(value)

  test "an amount becomes the nearest fraction from halves to eighths" do
    assert_equal Rational(1, 3), nearest(0.33).amount
    assert_equal Rational(2, 3), nearest(0.66).amount
    assert_equal Rational(1, 4), nearest(0.25).amount
    assert_equal Rational(2, 5), nearest(0.4).amount
    assert_equal Rational(1, 6), nearest(0.17).amount
    assert_equal Rational(1, 7), nearest(0.14).amount
    assert_equal Rational(3, 8), nearest(0.38).amount
    assert_equal Rational(5, 2), nearest(2.5).amount
  end

  test "an eighth is the smallest step" do
    assert_equal Rational(1, 8), nearest(0.1).amount
    assert_equal Rational(1), nearest(0.95).amount
    assert_equal Rational(2), nearest(2.04).amount
  end

  test "a positive amount never rounds away to nothing" do
    assert_equal Rational(1, 8), nearest(0.01).amount
    assert_equal Rational(0), nearest(0).amount
  end

  test "halfway between two, the simpler fraction wins" do
    assert_equal Rational(1), nearest(1.0625).amount
  end

  test "reads as a whole number and a fraction" do
    assert_equal "2", nearest(2).to_s
    assert_equal "⅓", nearest(0.33).to_s
    assert_equal "1 ½", nearest(1.5).to_s
    assert_equal "1 3/7", nearest(1.43).to_s
  end
end
