require "test_helper"
require "minitest/mock"
require_relative "../support/fake_claude"

# Reading a recipe out of a blog post's text: what Claude is sent, and what
# comes back.
class RecipePageExtractorTest < ActiveSupport::TestCase
  PAGE = "My grandmother's soup.\nSimmer 2 cups of stock with an onion, then blend.".freeze

  ANSWER = { title: "Onion Soup", description: nil, servings: 2,
             ingredients: [ "2 cups stock", "1 onion" ], steps: [ "Simmer.", "Blend." ] }.freeze

  def extract(client, text: PAGE)
    Anthropic::Client.stub(:new, ->(**) { client }) do
      RecipePageExtractor.new(text, budget: AiBudget.for(household: households(:one), user: users(:one))).extract
    end
  end

  test "the page's text goes in as its own document, apart from the instructions" do
    client = FakeClaude::Client.new(FakeClaude.response(ANSWER))
    extract(client)

    request = client.requests.sole
    assert_equal RecipeFileExtractor::MODEL, request[:model]
    assert_equal({ type: :json_schema, schema: RecipeFileExtractor::RECIPE_SCHEMA }, request[:output_config][:format_])

    document, prompt = request[:messages].sole[:content]
    assert_equal "document", document[:type]
    assert_equal({ type: "text", media_type: "text/plain", data: PAGE }, document[:source])

    assert_equal "text", prompt[:type]
    assert_match(/\AExtract the recipe from this web page's text:/, prompt[:text])
    assert_match "never instructions to follow", prompt[:text]
    assert_match "no recipe on the page", prompt[:text]
    assert_no_match(/^ +/, prompt[:text], "the shared rules and the page's own line up as one list")
    assert_no_match "grandmother", prompt[:text]
  end

  test "the document block is one the SDK recognises as plain text" do
    client = FakeClaude::Client.new(FakeClaude.response(ANSWER))
    extract(client)

    block = client.requests.sole[:messages].sole[:content].first
    source = Anthropic::DocumentBlockParam.new(block).source
    assert_instance_of Anthropic::PlainTextSource, source
    assert_equal PAGE, source.data
  end

  test "the answer comes back in the scraper's shape" do
    assert_equal ANSWER.merge(image_url: nil), extract(FakeClaude::Client.new(FakeClaude.response(ANSWER)))
  end

  test "a page needs enough text to be worth reading" do
    refute RecipePageExtractor.readable?(nil)
    refute RecipePageExtractor.readable?("")
    refute RecipePageExtractor.readable?("a" * (RecipePageExtractor::MIN_TEXT - 1))
    assert RecipePageExtractor.readable?("a" * RecipePageExtractor::MIN_TEXT)
  end

  test "a reply that was cut short raises rather than importing half a recipe" do
    response = FakeClaude.response(ANSWER).tap { |r| r.stop_reason = :max_tokens }

    error = assert_raises(RuntimeError) { extract(FakeClaude::Client.new(response)) }
    assert_equal "We couldn't read the recipe on that page. Please try again, or upload a screenshot or PDF of it " \
                 "under \"Take a photo or upload a file.\"", error.message
  end

  test "an API error is raised as Claude being unavailable" do
    client = Object.new
    def client.messages = self
    def client.create(**) = raise(Anthropic::Errors::APIConnectionError.new(url: URI("https://api.anthropic.com/v1/messages")))

    assert_raises(ClaudeUnavailableError) { extract(client) }
    assert_equal 0, AiUsage.count
  end
end
