require "test_helper"

# The app-wide monthly limits: one row, changes audited.
class AiLimitTest < ActiveSupport::TestCase
  setup do
    @admin = users(:three).tap { |user| user.update!(app_admin: true) }
  end

  test "there are no limits until an admin sets one, and reading doesn't create the row" do
    limits = AiLimit.current
    assert_nil limits.default_household_allowance_micros
    assert_nil limits.monthly_ceiling_micros
    assert_equal 0, AiLimit.count
  end

  test "changing limits keeps one row and writes an audit record with old and new values" do
    AiLimit.change!(admin: @admin, default_household_allowance_micros: 5_000_000, monthly_ceiling_micros: nil)
    AiLimit.change!(admin: @admin, default_household_allowance_micros: 2_000_000, monthly_ceiling_micros: 50_000_000)

    assert_equal 1, AiLimit.count
    assert_equal [ 2_000_000, 50_000_000 ], AiLimit.current.values_at(:default_household_allowance_micros, :monthly_ceiling_micros)

    action = AdminAction.where(action: "ai_limits_changed").last
    assert_equal @admin, action.admin
    assert_equal({ "default_household_allowance_micros" => { "was" => 5_000_000, "now" => 2_000_000 },
                   "monthly_ceiling_micros" => { "was" => nil, "now" => 50_000_000 } }, action.details)
  end

  test "saving the same values writes no audit record" do
    AiLimit.change!(admin: @admin, default_household_allowance_micros: 5_000_000)
    assert_no_difference("AdminAction.count") { AiLimit.change!(admin: @admin, default_household_allowance_micros: 5_000_000) }
  end

  test "losing the race to create the row becomes an update" do
    AiLimit.create!(id: AiLimit::SINGLETON_ID) # another admin got there first…
    calls = 0
    # …after this one looked and found no row.
    current = -> { (calls += 1) == 1 ? AiLimit.new(id: AiLimit::SINGLETON_ID) : AiLimit.find(AiLimit::SINGLETON_ID) }

    AiLimit.stub(:current, current) { AiLimit.change!(admin: @admin, monthly_ceiling_micros: 1_000) }
    assert_equal [ 1, 1_000 ], [ AiLimit.count, AiLimit.current.monthly_ceiling_micros ]
  end

  test "dollars from a form become micro-dollars" do
    assert_equal 5_000_000, AiLimit.micros_from_dollars("5")
    assert_equal 2_500_000, AiLimit.micros_from_dollars(" $2.50 ")
    assert_equal 1_234_000_000, AiLimit.micros_from_dollars("1,234")
    assert_equal 1_500, AiLimit.micros_from_dollars("0.0015")
    assert_nil AiLimit.micros_from_dollars("")
    assert_nil AiLimit.micros_from_dollars(nil)
    assert_raises(ArgumentError) { AiLimit.micros_from_dollars("-1") }
    assert_raises(ArgumentError) { AiLimit.micros_from_dollars("lots") }
  end
end
