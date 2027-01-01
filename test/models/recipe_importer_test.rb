require "test_helper"
require "minitest/mock"
require_relative "../support/fake_claude"
require_relative "../support/fake_ingredient_assistant"

# The import pauses after matching so the user can vet each match; these cover
# the pause, what gets persisted across it, and how the resume honours the
# user's ticks.
class RecipeImporterTest < ActiveSupport::TestCase
  FakeScraper = Struct.new(:data) { def scrape = data }

  SCRAPED = {
    title: "Test Bake",
    description: "A test",
    servings: 4,
    ingredients: ["2 tablespoons olive oil", "1 cup zzqqx flour"],
    steps: ["Mix it", "Bake it"]
  }.freeze

  setup do
    @user = users(:one)
    @olive_oil = Ingredient.create!(household: households(:one), ingredient: "Olive oil", family: "fat")
    @job = @user.recipe_import_jobs.create!(url: "https://example.com/r", status: :pending,
                                            progress: 0, total_steps: 5)
  end

  def run_match_phase
    IngredientAssistant.stub(:new, FakeIngredientAssistant.new) do
      RecipeScraper.stub(:new, FakeScraper.new(SCRAPED)) do
        RecipeImporter.new(@job).perform
      end
    end
    @job.reload
  end

  def run_resume
    IngredientAssistant.stub(:new, FakeIngredientAssistant.new) do
      RecipeImporter.new(@job).resume_after_confirmation
    end
    @job.reload
  end

  test "the import stops at the confirmation gate instead of creating the recipe" do
    run_match_phase

    assert @job.awaiting_confirmation?
    assert_equal "Confirm ingredient matches", @job.current_step
    assert_nil @job.recipe_id
    assert_equal 0, Recipe.where(title: "Test Bake").count
  end

  test "the paused job carries the matches the user needs to see" do
    run_match_phase

    matches = @job.ingredient_matches
    assert_equal 2, matches.length

    oil = matches.first
    assert_equal "2 tablespoons olive oil", oil.original
    assert_equal @olive_oil.id, oil.match_id
    assert_equal "Olive oil", oil.match_name
    assert oil.matched?

    flour = matches.last
    refute flour.matched?
    assert flour.creates_new_ingredient?
  end

  test "matches survive the JSON round trip as real ingredient records" do
    run_match_phase

    rehydrated = RecipeImporter.deserialize_results(@job.reload.matched_ingredients)
    assert_equal [@olive_oil, nil], rehydrated.map { |r| r[:match] }
    assert_equal "olive oil", rehydrated.first[:parsed][:name]
  end

  test "a confirmed match is reused and everything else becomes a new ingredient" do
    run_match_phase
    @job.apply_ingredient_confirmations!(["0"])

    assert_difference("Ingredient.count", 1) do
      run_resume
    end

    assert @job.completed?
    recipe = @job.recipe
    assert_equal "Test Bake", recipe.title
    assert_equal 2, recipe.steps.count

    used = recipe.recipe_ingredients.includes(:ingredient).map { |ri| ri.ingredient }
    assert_includes used, @olive_oil
    assert_equal ["Zzqqx flour"], (used - [@olive_oil]).map(&:ingredient)
  end

  test "a line's trailing prep note lands on the recipe line, not in the ingredient's name" do
    scraped = SCRAPED.merge(ingredients: [ "2 tablespoons olive oil, divided", "1/3 cup zzqqx flour" ])
    IngredientAssistant.stub(:new, FakeIngredientAssistant.new) do
      RecipeScraper.stub(:new, FakeScraper.new(scraped)) { RecipeImporter.new(@job).perform }
    end
    @job.reload.apply_ingredient_confirmations!([ "0" ])
    run_resume

    lines = @job.recipe.recipe_ingredients.includes(:ingredient).index_by { |ri| ri.ingredient.ingredient }
    assert_equal "divided", lines["Olive oil"].preparation
    assert_nil lines["Zzqqx flour"].preparation
    assert_in_delta 1.0 / 3, lines["Zzqqx flour"].quantity, 1e-9, "a third stays a third"
  end

  test "markup in an imported step is kept as text, not rendered" do
    scraped = SCRAPED.merge(steps: [ %(Mix it. <a href="https://evil.example">Watch</a> <img src="https://evil.example/p.gif">) ])
    IngredientAssistant.stub(:new, FakeIngredientAssistant.new) do
      RecipeScraper.stub(:new, FakeScraper.new(scraped)) { RecipeImporter.new(@job).perform }
    end
    @job.reload.apply_ingredient_confirmations!([])
    run_resume

    html = @job.recipe.steps.first.content.body.to_html
    assert_no_match(/<a|<img/, html)
    assert_includes @job.recipe.steps.first.content.to_plain_text, '<a href="https://evil.example">Watch</a>'
  end

  test "an unticked match is discarded and a new ingredient is created in its place" do
    run_match_phase
    @job.apply_ingredient_confirmations!([]) # user ticked nothing

    assert_difference("Ingredient.count", 2) do
      run_resume
    end

    used = @job.recipe.recipe_ingredients.includes(:ingredient).map(&:ingredient)
    refute_includes used, @olive_oil, "the rejected match must not be reused"
    assert_equal ["Olive oil", "Zzqqx flour"], used.map(&:ingredient).sort
    assert used.all? { |i| i.created_by == @user }
  end

  test "lines with no ingredient in them are skipped, not matched to something" do
    scraped = SCRAPED.merge(ingredients: [ "2 cups", "", "2 tbsp. fresh chopped", "2 tablespoons olive oil" ])
    IngredientAssistant.stub(:new, FakeIngredientAssistant.new) do
      RecipeScraper.stub(:new, FakeScraper.new(scraped)) { RecipeImporter.new(@job).perform }
    end

    assert_equal [ "2 tablespoons olive oil" ], @job.reload.ingredient_matches.map(&:original)
  end

  test "unticking everything doesn't fail on a nameless line from before they were skipped" do
    run_match_phase
    rows = @job.matched_ingredients + [ { "parsed" => { "original" => "2 cups", "name" => "", "search_name" => "" },
                                          "match_id" => @olive_oil.id, "confidence" => 0.95, "method" => "partial" } ]
    @job.update!(matched_ingredients: rows)
    @job.apply_ingredient_confirmations!([])

    assert_difference("Ingredient.count", 2) { run_resume }

    assert @job.completed?
    assert_equal [ "Olive oil", "Zzqqx flour" ], @job.recipe.ingredients.map(&:ingredient).sort
  end

  test "unticking clears the stored match so the UI stops showing it" do
    run_match_phase
    @job.apply_ingredient_confirmations!([])

    oil = @job.ingredient_matches.first
    refute oil.matched?
    assert_equal false, oil.confirmed
    assert_equal 0, @job.matched_ingredient_count
    assert_equal 2, @job.new_ingredient_count
  end

  test "an index the user never saw cannot resurrect a match" do
    run_match_phase
    @job.apply_ingredient_confirmations!(["1"]) # the unmatched row

    flour = @job.ingredient_matches.last
    refute flour.matched?, "confirming a row with no match must not invent one"
  end

  test "resume records a failure on the job rather than leaving it hanging" do
    run_match_phase
    @job.update!(scraped_data: nil)

    assert_raises(NoMethodError) do
      IngredientAssistant.stub(:new, FakeIngredientAssistant.new) { RecipeImporter.new(@job).resume_after_confirmation }
    end

    assert @job.reload.failed?
    assert @job.error_message.present?
  end

  test "a match from another household is copied in rather than linked to" do
    @olive_oil.update!(household: households(:two))
    run_match_phase
    assert_equal @olive_oil.id, @job.ingredient_matches.first.match_id, "falls back to anyone's ingredients"

    @job.apply_ingredient_confirmations!(["0"])
    run_resume

    oil = @job.recipe.ingredients.find_by(ingredient: "Olive oil")
    refute_equal @olive_oil, oil
    assert_equal households(:one), oil.household
    assert_equal @olive_oil, oil.source_ingredient
  end

  test "the household's own ingredient wins over another household's" do
    @olive_oil.update!(household: households(:two))
    ours = households(:one).ingredients.create!(ingredient: "Olive oil", family: "fat")

    run_match_phase

    assert_equal ours.id, @job.ingredient_matches.first.match_id
  end

  test "new ingredients from an import belong to the importer's household" do
    run_match_phase
    @job.apply_ingredient_confirmations!(["0"])
    run_resume

    flour = @job.recipe.ingredients.find_by(ingredient: "Zzqqx flour")
    assert_equal households(:one), flour.household
  end

  # ── Pages with no recipe data to scrape: their text is read by Claude ──

  FakeBlogPost = Struct.new(:data, :page_text) { def scrape = data }

  # What RecipeScraper makes of a recipe written out in a blog post.
  UNSCRAPED = { title: "My Blog", description: "All about soup", servings: nil, ingredients: [], steps: [],
                image_url: "https://example.com/soup.jpg" }.freeze
  POST = ("Warm two tablespoons of olive oil, then stir in the flour. " * 10).freeze
  READ = { title: "Blog Soup", description: nil, servings: 4,
           ingredients: [ "2 tablespoons olive oil", "1 cup zzqqx flour" ], steps: [ "Warm the oil.", "Stir in the flour." ] }.freeze
  NOT_FOUND = { title: "", description: nil, servings: nil, ingredients: [], steps: [] }.freeze

  # Runs the import on a page, with Claude giving `answer` (nil: it mustn't be
  # called). Returns the error it failed with, if it did.
  def import_page(scraped, text: POST, answer: nil)
    claude = ->(**) { answer ? FakeClaude::Client.new(FakeClaude.response(answer)) : flunk("Claude shouldn't be called") }

    Anthropic::Client.stub(:new, claude) do
      IngredientAssistant.stub(:new, FakeIngredientAssistant.new) do
        RecipeScraper.stub(:new, FakeBlogPost.new(scraped, text)) { RecipeImporter.new(@job).perform }
      end
    end
    nil
  rescue RuntimeError => e
    e
  ensure
    @job.reload
  end

  test "a recipe written out in a blog post is read from the page's text" do
    assert_nil import_page(UNSCRAPED, answer: READ)

    assert @job.awaiting_confirmation?
    assert_equal READ[:ingredients], @job.scraped_data["ingredients"]
    assert_equal READ[:steps], @job.scraped_data["steps"]
    assert_equal READ[:ingredients], @job.ingredient_matches.map(&:original)
    assert_equal @olive_oil.id, @job.ingredient_matches.first.match_id
  end

  test "what the AI read wins, and what was scraped fills its gaps" do
    import_page(UNSCRAPED, answer: READ)

    assert_equal [ "Blog Soup", 4, "All about soup", "https://example.com/soup.jpg" ],
                 @job.scraped_data.values_at("title", "servings", "description", "image_url")
  end

  test "reading a page is metered as one recipe_import" do
    import_page(UNSCRAPED, answer: READ)

    usage = AiUsage.sole
    assert_equal [ "recipe_import", households(:one), @user ], [ usage.feature, usage.household, usage.user ]
  end

  test "a page the AI finds no recipe on says so" do
    error = import_page(UNSCRAPED, answer: NOT_FOUND)

    assert_equal RecipeImporter::NO_RECIPE_ON_PAGE, error.message
    assert @job.failed?
    assert_equal RecipeImporter::NO_RECIPE_ON_PAGE, @job.error_message
    assert_equal UNSCRAPED.values_at(:title, :image_url), @job.scraped_data.values_at("title", "image_url")
  end

  test "a page with hardly any text isn't sent to Claude" do
    import_page(UNSCRAPED, text: "Please enable JavaScript.")

    assert @job.failed?
    assert_equal RecipeImporter::NO_RECIPE_ON_PAGE, @job.error_message
  end

  test "a page that scraped fine isn't sent to Claude" do
    assert_nil import_page(SCRAPED)

    assert @job.awaiting_confirmation?
    assert_equal SCRAPED[:ingredients], @job.scraped_data["ingredients"]
  end

  test "a page with ingredients but no steps anywhere says which is missing" do
    import_page(UNSCRAPED.merge(ingredients: SCRAPED[:ingredients]), answer: NOT_FOUND)

    assert @job.failed?
    assert_equal "No steps found (0 steps)", @job.error_message
  end

  test "ingredients the AI read go with steps that were scraped" do
    assert_nil import_page(UNSCRAPED.merge(steps: SCRAPED[:steps]), answer: READ.merge(steps: []))

    assert @job.awaiting_confirmation?
    assert_equal READ[:ingredients], @job.scraped_data["ingredients"]
    assert_equal SCRAPED[:steps], @job.scraped_data["steps"]
  end

  test "a page the AI finds only ingredients on says the steps are missing" do
    import_page(UNSCRAPED, answer: READ.merge(steps: []))

    assert @job.failed?
    assert_equal "No steps found (0 steps)", @job.error_message
  end

  test "an AI answer of 0 servings gets the default" do
    assert_nil import_page(UNSCRAPED, answer: READ.merge(servings: 0))
    run_resume

    assert_equal 4, @job.saved_recipe.servings
  end

  test "a used-up AI allowance is what the user is told, without calling Claude" do
    households(:one).update!(ai_allowance_micros: 0)

    assert_raises(AiBudget::LimitReached) { import_page(UNSCRAPED) }

    assert @job.reload.failed?
    assert_match "Your household has used this month's AI allowance", @job.error_message
  end

  test "a file with no recipe in it says so" do
    @job.update!(url: nil, source_file: "%PDF-1.4", source_content_type: "application/pdf")

    Anthropic::Client.stub(:new, ->(**) { FakeClaude::Client.new(FakeClaude.response(NOT_FOUND)) }) do
      assert_raises(RuntimeError) { RecipeImporter.new(@job).perform_from_file }
    end

    assert @job.reload.failed?
    assert_equal RecipeImporter::NO_RECIPE_IN_FILE, @job.error_message
  end

  # ── Saved recipes are never reported as failed imports ──

  test "a progress broadcast that fails doesn't fail the import" do
    run_match_phase
    @job.update!(status: :resolving_with_ai)
    @job.define_singleton_method(:broadcast_replace_to) do |*|
      raise Redis::CannotConnectError, "Error connecting to Redis"
    end

    run_resume

    assert @job.completed?
    assert_nil @job.error_message
    assert_equal 1, Recipe.where(title: "Test Bake").count
  end

  test "an error after the recipe is committed still records the import as completed" do
    run_match_phase
    @job.update!(status: :resolving_with_ai)
    failed_once = false
    @job.define_singleton_method(:update!) do |attributes|
      if attributes[:status] == :completed && !failed_once
        failed_once = true
        raise ActiveRecord::StatementInvalid, "connection lost"
      end
      super(attributes)
    end

    recipe = IngredientAssistant.stub(:new, FakeIngredientAssistant.new) { RecipeImporter.new(@job).resume_after_confirmation }

    @job.reload
    assert @job.completed?
    assert_equal recipe.id, @job.recipe_id
    assert_equal 1, Recipe.where(title: "Test Bake").count
  end

  test "resuming an import that already saved its recipe doesn't save it again" do
    run_match_phase
    run_resume
    first = @job.recipe

    assert_equal first, IngredientAssistant.stub(:new, FakeIngredientAssistant.new) { RecipeImporter.new(@job).resume_after_confirmation }
    assert_equal 1, Recipe.where(title: "Test Bake").count
  end

  # ── Nutrition estimates ──

  # What the real Claude client returns: parsed JSON (string keys), and the
  # model is free to recapitalise the name.
  class JsonIngredientAssistant < FakeIngredientAssistant
    def estimate_nutrition_facts(ingredients)
      ingredients.map do |i|
        { "name" => i[:name].to_s.titleize, "calories" => 364, "protein" => 10.0, "total_fat" => 1.0,
          "total_carb" => 76.0, "serving_size" => 100, "serving_unit" => "g", "unit_price" => 4.25, "unit_servings" => 20 }
      end
    end
  end

  test "an AI nutrition estimate (string keys) is saved on the new ingredient" do
    run_match_phase
    IngredientAssistant.stub(:new, JsonIngredientAssistant.new) { RecipeImporter.new(@job).resume_after_confirmation }

    flour = @job.reload.recipe.ingredients.find_by(ingredient: "Zzqqx flour")
    assert_equal 364, flour.nutrition_fact.calories
    assert_equal "g", flour.nutrition_fact.serving_unit
    assert_equal 4.25, flour.unit_price
    assert_equal 20, flour.unit_servings
  end

  class SkewedIngredientAssistant < FakeIngredientAssistant
    def estimate_nutrition_facts(ingredients)
      ingredients.map do |i|
        { "name" => i[:name], "calories" => -50, "protein" => "lots", "total_fat" => 1e12,
          "total_carb" => 76.0, "serving_size" => 100, "serving_unit" => "g", "unit_price" => -4, "unit_servings" => 20 }
      end
    end
  end

  test "an estimate that isn't a sensible number is left blank" do
    run_match_phase
    IngredientAssistant.stub(:new, SkewedIngredientAssistant.new) { RecipeImporter.new(@job).resume_after_confirmation }

    flour = @job.reload.recipe.ingredients.find_by(ingredient: "Zzqqx flour")
    assert_nil flour.nutrition_fact.calories
    assert_nil flour.nutrition_fact.protein
    assert_nil flour.nutrition_fact.total_fat
    assert_equal 76.0, flour.nutrition_fact.total_carb
    assert_nil flour.unit_price
  end

  test "the offline fallback estimate (symbol keys) is still saved" do
    run_match_phase
    run_resume

    flour = @job.recipe.ingredients.find_by(ingredient: "Zzqqx flour")
    assert_equal 10, flour.nutrition_fact.calories
    assert_equal 1.5, flour.unit_price
  end
end
