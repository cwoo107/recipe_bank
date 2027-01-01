require "test_helper"
require "minitest/mock"
require_relative "../support/fake_claude"

# What's made of Claude's answer for an uploaded recipe (RecipePageExtractor
# shares it for web pages).
class RecipeFileExtractorTest < ActiveSupport::TestCase
  ANSWER = { title: "Onion Soup", description: nil, servings: 2,
             ingredients: [ "2 cups stock", "1 onion" ], steps: [ "Simmer.", "Blend." ] }.freeze

  def extract(response)
    file = StringIO.new("%PDF-1.4")
    file.define_singleton_method(:content_type) { "application/pdf" }

    Anthropic::Client.stub(:new, ->(**) { FakeClaude::Client.new(response) }) do
      RecipeFileExtractor.new(file, budget: AiBudget.for(household: households(:one), user: users(:one))).extract
    end
  end

  def logged_warnings
    warnings = []
    Rails.logger.stub(:warn, ->(message = nil, &block) { warnings << (message || block&.call) }) { yield }
    warnings.join("\n")
  end

  test "blank ingredients and steps are dropped, and the rest trimmed" do
    recipe = extract(FakeClaude.response(ANSWER.merge(ingredients: [ "", " 1 onion ", "  " ], steps: [ "\n", "Simmer." ])))

    assert_equal [ "1 onion" ], recipe[:ingredients]
    assert_equal [ "Simmer." ], recipe[:steps]
  end

  test "an answer of nothing but blanks is no recipe" do
    recipe = extract(FakeClaude.response(ANSWER.merge(ingredients: [ "" ], steps: [ " " ])))

    assert_empty recipe[:ingredients]
    assert_empty recipe[:steps]
  end

  test "servings that can't be right are left out" do
    assert_equal 2, extract(FakeClaude.response(ANSWER))[:servings]
    [ 0, -1, nil ].each do |servings|
      assert_nil extract(FakeClaude.response(ANSWER.merge(servings:)))[:servings]
    end
  end

  test "a refusal is logged with its reason, and the user told what to try" do
    response = FakeClaude.response(ANSWER)
    response.stop_reason  = :refusal
    response.stop_details = Struct.new(:category).new(:cyber)

    error = nil
    log = logged_warnings { error = assert_raises(RuntimeError) { extract(response) } }

    assert_equal "We couldn't read a recipe from that file. Please try again, or try a clearer photo or PDF.", error.message
    assert_match "RecipeFileExtractor", log
    assert_match "stop_reason refusal — cyber", log
  end
end
