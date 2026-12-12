require "test_helper"

# Turning a response's tokens into an estimated cost (micro-dollars).
class AiPriceListTest < ActiveSupport::TestCase
  test "input and output at Haiku 5.5's list prices" do
    # $0.10 / $0.50 per million tokens: 0.1 and 0.5 micro-dollars a token.
    assert_equal 1_500, AiPriceList.cost_micros(model: "claude-haiku-5-5", input_tokens: 10_000, output_tokens: 1_000)
  end

  test "cache reads at a tenth of input, cache writes at 1.25x, unless the model lists its own" do
    # 10,000 cache reads at 0.01 + 4,000 cache writes at 0.125 + 1,000 in at 0.1
    assert_equal 100 + 500 + 100,
                 AiPriceList.cost_micros(model: "claude-haiku-5-5", input_tokens: 1_000,
                                         cache_read_input_tokens: 10_000, cache_creation_input_tokens: 4_000)

    # Sonnet 5.5 lists cache reads at $0.10 (not 0.1x of $2.00 = $0.20).
    assert_equal 100, AiPriceList.cost_micros(model: "claude-sonnet-5-5", cache_read_input_tokens: 1_000)
    assert_equal 2_500, AiPriceList.cost_micros(model: "claude-sonnet-5-5", cache_creation_input_tokens: 1_000)
  end

  test "a Haiku 5.5 prompt over 100K tokens is priced at the long-context rate" do
    # Exactly 100K is still the standard rate…
    assert_equal 10_000 + 500, AiPriceList.cost_micros(model: "claude-haiku-5-5", input_tokens: 100_000, output_tokens: 1_000)
    # …past it, everything is $0.50 / $2.50; cache tokens count toward the size.
    assert_equal 50_000 + 2_500 + 250,
                 AiPriceList.cost_micros(model: "claude-haiku-5-5", input_tokens: 100_000, output_tokens: 1_000,
                                         cache_read_input_tokens: 5_000)
  end

  test "rounds to the nearest micro-dollar" do
    assert_equal 0, AiPriceList.cost_micros(model: "claude-haiku-5-5", input_tokens: 4)
    assert_equal 1, AiPriceList.cost_micros(model: "claude-haiku-5-5", input_tokens: 5)
  end

  test "an unknown model has no cost, and says so in the log" do
    log = StringIO.new
    Rails.logger.stub(:warn, ->(message) { log << message }) do
      assert_nil AiPriceList.cost_micros(model: "claude-unknown-9", input_tokens: 1_000, output_tokens: 1_000)
    end
    assert_match "claude-unknown-9", log.string
  end

  test "every model the app calls is priced" do
    [ RecipeFileExtractor::MODEL, ReceiptExtractor::MODEL, IngredientAssistant::MODEL ].each do |model|
      assert AiPriceList.priced?(model), "#{model} has no price"
    end
  end
end
