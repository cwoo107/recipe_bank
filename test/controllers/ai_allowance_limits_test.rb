require "test_helper"
require "minitest/mock"

# Once the household's monthly AI allowance (or the app's ceiling) is used
# up, uploads that need Claude are turned away before anything is stored or
# queued, with a plain message; the household page shows admins roughly how
# much is used.
class AiAllowanceLimitsTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    @household = households(:one)
    @admin = users(:three).tap { |user| user.update!(app_admin: true) }
    sign_in users(:one)
  end

  def use_up_allowance
    @household.update!(ai_allowance_micros: 1_000)
    AiUsage.create!(household: @household, feature: "recipe_import", model: "claude-haiku-5-5", cost_micros: 1_000)
  end

  def pdf_upload = Rack::Test::UploadedFile.new(StringIO.new("%PDF-1.4 fake"), "application/pdf", original_filename: "soup.pdf")

  def with_ingredient_ai(provider, &)
    previous = ENV["INGREDIENT_AI"]
    ENV["INGREDIENT_AI"] = provider
    yield
  ensure
    ENV["INGREDIENT_AI"] = previous
  end

  test "a recipe file import at the limit stores and queues nothing" do
    use_up_allowance

    assert_no_difference("RecipeImportJob.count") { post create_from_file_recipe_imports_url, params: { file: pdf_upload } }

    assert_redirected_to new_recipe_import_path
    assert_no_enqueued_jobs
    follow_redirect!
    assert_match(/Your household has used this month&#39;s AI allowance\. It resets on \w+ 1\. Recipes can still be added by hand\./, response.body)
  end

  test "a URL import at the limit is turned away when it would use Claude" do
    use_up_allowance

    with_ingredient_ai("claude") do
      assert_no_difference("RecipeImportJob.count") { post recipe_imports_url, params: { url: "https://example.com/soup" } }
    end
    assert_redirected_to new_recipe_import_path
    assert_no_enqueued_jobs
  end

  test "a URL import on Ollama doesn't need the Claude allowance" do
    use_up_allowance

    with_ingredient_ai("ollama") do
      assert_enqueued_jobs(1, only: ProcessRecipeImportJob) { post recipe_imports_url, params: { url: "https://example.com/soup" } }
    end
  end

  test "the import page says so before anyone tries" do
    use_up_allowance
    get new_recipe_import_url
    assert_select "#ai_limit_notice", text: /Recipes can still be added by hand/

    @household.update!(ai_allowance_unlimited: true)
    get new_recipe_import_url
    assert_select "#ai_limit_notice", count: 0
  end

  test "a receipt scan at the limit stores and queues nothing" do
    use_up_allowance
    week = Date.new(2026, 2, 9)

    assert_no_difference("ReceiptScan.count") do
      post receipt_scans_url, params: { file: pdf_upload, week_of: week.to_s }
    end

    assert_redirected_to new_receipt_scan_path(date: week)
    assert_no_enqueued_jobs
    follow_redirect!
    assert_select "#ai_limit_notice", text: /used this month's AI allowance.*checked off by hand/
  end

  test "when only the app-wide ceiling is hit, the household isn't blamed" do
    AiLimit.change!(admin: @admin, monthly_ceiling_micros: 1_000)
    AiUsage.create!(household: households(:two), feature: "receipt_scan", model: "claude-haiku-5-5", cost_micros: 1_000)

    post receipt_scans_url, params: { file: pdf_upload, week_of: Date.current.to_s }
    follow_redirect!
    assert_select "#ai_limit_notice", text: /\AAI features are paused until \w+ 1\. Your grocery list/
    assert_no_match "Your household has used", response.body
  end

  test "under the limit, uploads go ahead as before" do
    @household.update!(ai_allowance_micros: 1_000_000)
    assert_enqueued_jobs(1, only: ProcessRecipeImportJob) { post create_from_file_recipe_imports_url, params: { file: pdf_upload } }
  end

  test "household admins see roughly how much of the allowance is used, and when it resets" do
    @household.update!(ai_allowance_micros: 4_000)
    AiUsage.create!(household: @household, feature: "recipe_import", model: "claude-haiku-5-5", cost_micros: 1_000)

    travel_to Time.utc(2026, 12, 12, 12) do
      get household_url
    end
    assert_select "#ai_allowance", text: /About 25% of this month's allowance is used\. It resets on January 1\./
    assert_no_match "$0.00", css_select("#ai_allowance").text
  end

  test "nothing is shown when the household is unlimited, or to limited members" do
    get household_url
    assert_select "#ai_allowance", count: 0

    @household.update!(ai_allowance_micros: 4_000)
    sign_in users(:two) # bob, a limited member
    get household_url
    assert_select "#ai_allowance", count: 0
  end
end
