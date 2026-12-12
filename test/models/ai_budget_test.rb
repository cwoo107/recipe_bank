require "test_helper"
require "minitest/mock"
require_relative "../support/fake_claude"

# AiBudget#spend: the metered doorway every Claude call goes through.
class AiBudgetTest < ActiveSupport::TestCase
  setup do
    @admin = users(:three).tap { |user| user.update!(app_admin: true) }
    @household = households(:one)
    @user = users(:one)
    @budget = AiBudget.for(household: @household, user: @user)
  end

  def spend(budget = @budget, response: FakeClaude.response({ ok: true }), feature: :recipe_import)
    budget.spend(feature:, model: "claude-haiku-5-5") { response }
  end

  # Usage already on the ledger this month.
  def spent(micros, household: @household, at: Time.current)
    AiUsage.create!(household:, feature: "recipe_import", model: "claude-haiku-5-5", cost_micros: micros, created_at: at)
  end

  def set_limits(default: nil, ceiling: nil)
    AiLimit.change!(admin: @admin, default_household_allowance_micros: default, monthly_ceiling_micros: ceiling)
  end

  test "records the response's usage and hands the response back unchanged" do
    response = FakeClaude.response({ ok: true }, input: 10_000, output: 1_000, cache_read: 2_000, cache_creation: 400)

    assert_difference "AiUsage.count", 1 do
      assert_same response, spend(response:)
    end

    usage = AiUsage.last
    assert_equal [ @household, @user, "recipe_import", "claude-haiku-5-5" ], [ usage.household, usage.user, usage.feature, usage.model ]
    assert_equal [ 10_000, 1_000, 2_000, 400 ],
                 [ usage.input_tokens, usage.output_tokens, usage.cache_read_input_tokens, usage.cache_creation_input_tokens ]
    assert_equal 1_000 + 500 + 20 + 50, usage.cost_micros
  end

  test "records the model the response names" do
    spend(response: FakeClaude.response({}, model: "claude-sonnet-5-5"))
    assert_equal "claude-sonnet-5-5", AiUsage.last.model
  end

  test "an unpriced model is recorded with its tokens and no cost" do
    spend(response: FakeClaude.response({}, model: "claude-unknown-9"))
    assert_equal [ 10_000, nil ], [ AiUsage.last.input_tokens, AiUsage.last.cost_micros ]
  end

  test "with no limits set, nothing is refused" do
    spent(10_000_000_000)
    assert @budget.available?
    assert_difference("AiUsage.count", 1) { spend }
  end

  test "refuses without calling once the default household allowance is used up" do
    set_limits(default: 5_000)
    spent(5_000)
    called = false

    error = assert_raises(AiBudget::LimitReached) do
      @budget.spend(feature: :recipe_import, model: "claude-haiku-5-5") { called = true }
    end

    refute called
    assert_equal :household, error.scope
    assert_equal Time.utc(Time.current.utc.year, Time.current.utc.month).next_month, error.resets_at
    assert_match "Your household has used this month's AI allowance. It resets on", error.user_message
    refute @budget.available?
  end

  test "another household's usage doesn't count against this one" do
    set_limits(default: 5_000)
    spent(9_000, household: households(:two))
    assert @budget.available?
  end

  test "is soft by one call: under the limit, the call goes through even if it takes the household over" do
    set_limits(default: 5_000)
    spent(4_999)
    spend(response: FakeClaude.response({}, input: 90_000))

    assert_equal 4_999 + 9_000 + 500, @budget.household_spent_micros
    assert_raises(AiBudget::LimitReached) { spend }
  end

  test "the app-wide ceiling stops everyone, without blaming the household" do
    set_limits(ceiling: 10_000)
    spent(10_000, household: households(:two))

    error = assert_raises(AiBudget::LimitReached) { spend }
    assert_equal :app, error.scope
    assert_match(/\AAI features are paused until \w+ 1\.\z/, error.user_message)
    assert_raises(AiBudget::LimitReached) { spend(AiBudget.for(household: nil)) }
  end

  test "work for no household only answers to the ceiling" do
    set_limits(default: 0)
    assert_difference("AiUsage.count", 1) { spend(AiBudget.for(household: nil)) }
    assert_nil AiUsage.last.household
  end

  test "a household's own allowance beats the default, higher or lower" do
    set_limits(default: 5_000)
    spent(2_000)
    assert @budget.available?

    @household.update!(ai_allowance_micros: 1_000) # lower
    assert_raises(AiBudget::LimitReached) { spend }

    spent(4_000) # 6,000: over the default
    @household.update!(ai_allowance_micros: 10_000) # higher
    assert @budget.available?
    assert_equal 60, @budget.percent_used
  end

  test "an unlimited override beats the default" do
    set_limits(default: 5_000)
    spent(50_000)
    @household.update!(ai_allowance_unlimited: true)

    assert @budget.available?
    assert_nil @budget.percent_used
  end

  test "a zero allowance means no AI at all" do
    @household.update!(ai_allowance_micros: 0)
    assert_raises(AiBudget::LimitReached) { spend }
    assert_equal 100, @budget.percent_used
  end

  test "months are calendar months in UTC" do
    set_limits(default: 5_000)

    travel_to Time.utc(2026, 11, 30, 23, 59) do
      spent(5_000)
      error = assert_raises(AiBudget::LimitReached) { spend }
      assert_equal Time.utc(2026, 12, 1), error.resets_at
      assert_equal "Your household has used this month's AI allowance. It resets on December 1.", error.user_message
    end

    # Midnight UTC is a new month, even where it's still November 30th.
    travel_to Time.utc(2026, 12, 1, 0, 0, 1) do
      Time.use_zone("Pacific Time (US & Canada)") do
        assert @budget.available?
        assert_equal 0, @budget.household_spent_micros
      end
    end
  end

  test "if the block raises, nothing is recorded and the error goes on" do
    assert_no_difference "AiUsage.count" do
      assert_raises(ClaudeUnavailableError) do
        @budget.spend(feature: :recipe_import, model: "claude-haiku-5-5") { raise ClaudeUnavailableError, "overloaded" }
      end
    end
  end

  test "a ledger failure doesn't fail the call" do
    response = FakeClaude.response({ ok: true })

    AiUsage.stub(:record!, ->(**) { raise ActiveRecord::StatementInvalid, "disk full" }) do
      assert_same response, spend(response:)
    end
    assert_equal 0, AiUsage.count
  end

  test "a response without usage is returned, unrecorded" do
    response = Struct.new(:content).new([])
    assert_no_difference("AiUsage.count") { assert_same response, spend(response:) }
  end

  test "an unknown feature is a programming error, caught before the call" do
    assert_raises(ArgumentError) { spend(feature: :fortune_telling) }
  end

  test "percent used is rounded and stops at 100" do
    @household.update!(ai_allowance_micros: 3_000)
    spent(1_000)
    assert_equal 33, @budget.percent_used
    spent(9_000)
    assert_equal 100, @budget.percent_used
  end

  test "checking a limit takes a few indexed queries" do
    set_limits(default: 5_000, ceiling: 100_000)
    assert_queries_count(3) { @budget.limit_reached }
    AiLimit.delete_all
    assert_queries_count(1) { @budget.limit_reached }
  end
end
