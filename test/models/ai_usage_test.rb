require "test_helper"
require_relative "../support/fake_claude"

class AiUsageTest < ActiveSupport::TestCase
  test "records a response's usage, cache tokens included, with its estimated cost" do
    usage = FakeClaude::Usage.new(input_tokens: 2_000, output_tokens: 300, cache_read_input_tokens: 1_000, cache_creation_input_tokens: nil)
    row = AiUsage.record!(household: households(:one), user: users(:one), feature: :receipt_scan, model: "claude-haiku-5-5", usage:)

    assert_equal [ 2_000, 300, 1_000, 0 ], [ row.input_tokens, row.output_tokens, row.cache_read_input_tokens, row.cache_creation_input_tokens ]
    assert_equal 200 + 150 + 10, row.cost_micros
    assert_equal "receipt_scan", row.feature
  end

  test "only known features" do
    row = AiUsage.new(feature: "nope", model: "claude-haiku-5-5")
    refute row.valid?
    assert_includes row.errors[:feature], "is not included in the list"
  end

  test "a month is a UTC calendar month" do
    month = AiUsage.month(Time.find_zone("Pacific Time (US & Canada)").local(2026, 11, 30, 20, 0)) # 04:00 UTC Dec 1
    assert_equal Time.utc(2026, 12, 1)...Time.utc(2027, 1, 1), month
  end
end
