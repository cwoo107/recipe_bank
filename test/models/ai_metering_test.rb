require "test_helper"
require "minitest/mock"
require_relative "../support/fake_claude"
require_relative "../support/fake_ingredient_assistant"

# Each place the app calls Claude is metered under the right feature and
# household (AiBudget), and stops cleanly once the allowance is used up.
class AiMeteringTest < ActiveJob::TestCase
  RECIPE = { title: "Photo Soup", description: nil, servings: 2, ingredients: [ "1 cup water" ], steps: [ "Boil it." ] }.freeze

  setup do
    @user = users(:one)
    @household = households(:one)
  end

  # IngredientAssistant on Claude with a stand-in client, keeping whatever
  # budget and feature its caller gives it.
  def claude_assistant(client)
    ->(**options) { IngredientAssistant.allocate.tap { |ai| ai.send(:initialize, provider: "claude", client:, **options) } }
  end

  def awaiting_resume
    job = @user.recipe_import_jobs.create!(status: :pending, progress: 0, total_steps: 5, url: "https://example.com/r",
                                           scraped_data: RECIPE)
    job.update!(matched_ingredients: [ { "parsed" => { "original" => "1 cup water", "name" => "Water", "search_name" => "water",
                                                       "quantity" => 1, "unit" => "cup" },
                                         "match_id" => nil, "confidence" => 0.0, "method" => nil } ],
                status: :resolving_with_ai)
    job
  end

  test "a recipe file import is metered as recipe_import for the household and user" do
    job = @user.recipe_import_jobs.create!(status: :pending, progress: 0, total_steps: 5,
                                           source_file: "%PDF-1.4", source_content_type: "application/pdf")

    Anthropic::Client.stub(:new, ->(**) { FakeClaude::Client.new(FakeClaude.response(RECIPE)) }) do
      IngredientAssistant.stub(:new, FakeIngredientAssistant.new) do
        ProcessRecipeImportJob.perform_now(job.id, "file")
      end
    end

    assert job.reload.awaiting_confirmation?
    usage = AiUsage.sole
    assert_equal [ "recipe_import", @household, @user, 1_500 ], [ usage.feature, usage.household, usage.user, usage.cost_micros ]
  end

  test "the import's ingredient AI calls are metered as recipe_import too" do
    job = awaiting_resume
    client = FakeClaude::Client.new(FakeClaude.response({ items: [] }))

    IngredientAssistant.stub(:new, claude_assistant(client)) { ProcessRecipeImportJob.perform_now(job.id, "resume") }

    assert job.reload.completed?
    assert_equal 2, client.requests.size # families, then nutrition for the new ingredient
    assert_equal [ [ "recipe_import", @household.id, @user.id ] ] * 2, AiUsage.pluck(:feature, :household_id, :user_id)
  end

  test "a receipt scan is metered as receipt_scan for the household and user" do
    scan = @household.receipt_scans.create!(user: @user, week_of: Date.current.beginning_of_week,
                                            source_file: "%PDF-1.4", source_content_type: "application/pdf")
    answer = { store_name: "Corner Market",
               items: [ { text: "MLK", name: "milk", quantity: 1, unit_price: 3.49, total_price: 3.49, by_weight: false, ingredient_id: nil } ] }

    Anthropic::Client.stub(:new, ->(**) { FakeClaude::Client.new(FakeClaude.response(answer)) }) do
      ProcessReceiptScanJob.perform_now(scan.id)
    end

    assert scan.reload.awaiting_confirmation?
    usage = AiUsage.sole
    assert_equal [ "receipt_scan", @household, @user ], [ usage.feature, usage.household, usage.user ]
  end

  test "ingredient enrichment is metered as ingredient_enrichment for the ingredient's household and creator" do
    ingredient = Ingredient.create!(household: @household, ingredient: "Smoked paprika", created_by: @user)
    client = FakeClaude::Client.new(FakeClaude.response({ items: [ { name: "Smoked paprika", family: "spices" } ] }))

    IngredientAssistant.stub(:new, claude_assistant(client)) { IngredientEnrichmentJob.perform_now(ingredient.id) }

    assert_equal "spices", ingredient.reload.family
    assert_equal [ [ "ingredient_enrichment", @household.id, @user.id ] ] * 2, AiUsage.pluck(:feature, :household_id, :user_id)
  end

  test "hitting the allowance between an import's calls fails it with the limit message, without a retry" do
    @household.update!(ai_allowance_micros: 1) # the first call takes it over
    job = awaiting_resume
    client = FakeClaude::Client.new(FakeClaude.response({ items: [] }))

    assert_nothing_raised do
      IngredientAssistant.stub(:new, claude_assistant(client)) { ProcessRecipeImportJob.perform_now(job.id, "resume") }
    end

    job.reload
    assert job.failed?
    assert_equal 1, client.requests.size
    assert_match(/\AYour household has used this month's AI allowance\. It resets on \w+ 1\. Recipes can still be added by hand\.\z/,
                 job.error_message)
    assert_enqueued_jobs 0
    assert_nil job.recipe_id
  end

  test "a receipt scan at the limit fails with the limit message" do
    @household.update!(ai_allowance_micros: 0)
    scan = @household.receipt_scans.create!(user: @user, week_of: Date.current.beginning_of_week,
                                            source_file: "%PDF-1.4", source_content_type: "application/pdf")

    Anthropic::Client.stub(:new, ->(**) { flunk "Claude shouldn't be called" }) do
      assert_nothing_raised { ProcessReceiptScanJob.perform_now(scan.id) }
    end

    assert scan.reload.failed?
    assert_match "Your household has used this month's AI allowance", scan.error_message
    assert_equal 0, AiUsage.count
  end

  test "enrichment at the limit leaves the ingredient as it was, and isn't retried" do
    @household.update!(ai_allowance_micros: 0)
    ingredient = Ingredient.create!(household: @household, ingredient: "Smoked paprika", created_by: @user)
    client = FakeClaude::Client.new(FakeClaude.response({ items: [] }))

    IngredientAssistant.stub(:new, claude_assistant(client)) { IngredientEnrichmentJob.perform_now(ingredient.id) }

    ingredient.reload
    assert_nil ingredient.family.presence
    assert_nil ingredient.unit_price
    assert_nil ingredient.nutrition_fact
    assert_empty client.requests
    assert_enqueued_jobs 0
  end

  test "enrichment that hits the limit part-way is dropped, not retried" do
    @household.update!(ai_allowance_micros: 1)
    ingredient = Ingredient.create!(household: @household, ingredient: "Smoked paprika", created_by: @user)
    client = FakeClaude::Client.new(FakeClaude.response({ items: [ { name: "Smoked paprika", family: "spices" } ] }))

    assert_nothing_raised do
      IngredientAssistant.stub(:new, claude_assistant(client)) { IngredientEnrichmentJob.perform_now(ingredient.id) }
    end
    assert_equal 1, client.requests.size
    assert_nil ingredient.reload.nutrition_fact
    assert_enqueued_jobs 0
  end

  test "enrichment on Ollama isn't held back by the Claude allowance" do
    @household.update!(ai_allowance_micros: 0)
    assert IngredientAssistant.new(provider: "ollama", budget: AiBudget.for(household: @household)).available?
    refute IngredientAssistant.new(provider: "claude", budget: AiBudget.for(household: @household)).available?
  end
end
