require "test_helper"

# The admin AI usage page and the monthly limits: the default household
# allowance, the app-wide ceiling, and a household's own allowance — each
# change audited (AdminAction).
class AdminAiUsageTest < ActionDispatch::IntegrationTest
  setup do
    @admin = users(:three).tap { |user| user.update!(app_admin: true) } # carol, owner of household two
    @household = households(:one)
  end

  def usage(household, micros, feature: "recipe_import", at: Time.current)
    AiUsage.create!(household:, feature:, model: "claude-haiku-5-5", input_tokens: 1_000, output_tokens: 100,
                    cost_micros: micros, created_at: at)
  end

  test "non-admins get a 404 for the page and every limit control" do
    sign_in users(:one)
    get admin_ai_usage_path
    assert_response :not_found

    sign_in users(:one)
    patch admin_ai_limits_path, params: { default_household_allowance: "0" }
    assert_response :not_found

    sign_in users(:one)
    patch admin_household_ai_allowance_path(@household), params: { setting: "unlimited" }
    assert_response :not_found

    assert_equal 0, AiLimit.count
    refute @household.reload.ai_allowance_unlimited?
  end

  test "the page shows this month's total, features, and households ranked by cost with their allowance" do
    AiLimit.change!(admin: @admin, default_household_allowance_micros: 10_000_000, monthly_ceiling_micros: 100_000_000)
    households(:two).update!(ai_allowance_unlimited: true)
    usage(@household, 2_500_000)
    usage(@household, 500_000, feature: "receipt_scan")
    usage(households(:two), 4_000_000)
    usage(nil, 1_000_000, feature: "ingredient_enrichment")
    usage(@household, 9_000_000, at: 2.months.ago) # another month
    sign_in @admin

    get admin_ai_usage_path
    assert_response :success
    assert_select "#admin_navbar a[href=?]", admin_ai_usage_path, text: "AI usage"
    assert_select "#ai_usage_total", text: /\$8\.00.*4.*\$100\.00\s*· 8% used.*\$1\.00/m
    assert_select "#ai_usage_features tbody tr", count: 3
    assert_select "#ai_usage_features tbody tr:first-child", text: /Recipe import/
    assert_select "#ai_usage_households tbody tr", count: 2
    assert_select "#ai_usage_households tbody tr:first-child", text: /Smith Household.*\$4\.00.*Unlimited/m
    assert_select "#ai_usage_households tbody tr:last-child", text: /Doe Household.*\$3\.00.*\$10\.00.*30%/m
    assert_match "not billing data", response.body
    assert_match "calendar months in UTC", response.body
  end

  test "the month switcher shows past months" do
    usage(@household, 9_000_000, at: Time.current.utc.beginning_of_month - 1.day)
    sign_in @admin

    last_month = (Time.current.utc.beginning_of_month - 1.day)
    get admin_ai_usage_path(month: last_month.strftime("%Y-%m"))
    assert_select "#ai_usage_total", text: /#{last_month.strftime('%B %Y')}.*\$9\.00/m
    assert_select "#ai_usage_months a", text: /#{Time.current.utc.strftime('%B %Y')} →/

    get admin_ai_usage_path(month: "nonsense")
    assert_select "#ai_usage_total", text: /#{Time.current.utc.strftime('%B %Y')} so far/
  end

  test "the household ranking is paginated and aggregated in SQL" do
    extra = 3.times.map do |index|
      owner = User.create!(email: "owner#{index}@example.com", password: "password123")
      Household.create!(owner:, family_name: "Household #{index}").tap { |household| usage(household, 1_000 * (index + 1)) }
    end

    report = AiUsageReport.new(Time.current)
    rows, more = assert_queries_count(2) { report.households(page: 1, per_page: 2) }
    assert_equal [ extra[2], extra[1] ], rows.map(&:household)
    assert more
    rows, more = report.households(page: 2, per_page: 2)
    assert_equal [ extra[0] ], rows.map(&:household)
    refute more
  end

  test "admins set the default allowance and the ceiling in dollars, and each change is audited" do
    sign_in @admin

    patch admin_ai_limits_path, params: { default_household_allowance: "2.50", monthly_ceiling: "" }
    assert_redirected_to admin_ai_usage_path
    assert_equal [ 2_500_000, nil ], AiLimit.current.values_at(:default_household_allowance_micros, :monthly_ceiling_micros)

    patch admin_ai_limits_path, params: { default_household_allowance: "", monthly_ceiling: "100" }
    assert_equal [ nil, 100_000_000 ], AiLimit.current.values_at(:default_household_allowance_micros, :monthly_ceiling_micros)

    actions = AdminAction.where(action: "ai_limits_changed").order(:id)
    assert_equal 2, actions.size
    assert_equal [ @admin ], actions.map(&:admin).uniq
    assert_equal({ "default_household_allowance_micros" => { "was" => 2_500_000, "now" => nil },
                   "monthly_ceiling_micros" => { "was" => nil, "now" => 100_000_000 } }, actions.last.details)

    follow_redirect!
    assert_select "#admin_history", text: /Changed the default household AI allowance from \$2\.50 to none; Changed the app-wide AI ceiling from none to \$100\.00/
    assert_select "input[name=monthly_ceiling][value='100']"
  end

  test "negative or nonsense amounts are refused and change nothing" do
    sign_in @admin

    [ "-5", "lots" ].each do |typed|
      patch admin_ai_limits_path, params: { default_household_allowance: typed, monthly_ceiling: "" }
      assert_redirected_to admin_ai_usage_path
      assert_match "Limits not saved", flash[:alert]
    end
    assert_equal 0, AiLimit.count
    assert_equal 0, AdminAction.where(action: "ai_limits_changed").count
  end

  test "a household's own allowance: an amount, unlimited, or back to the default — audited" do
    sign_in @admin

    patch admin_household_ai_allowance_path(@household), params: { setting: "custom", amount: "20" }
    assert_redirected_to admin_household_path(@household, anchor: "admin_ai_usage")
    assert_equal [ 20_000_000, false ], [ @household.reload.ai_allowance_micros, @household.ai_allowance_unlimited ]

    patch admin_household_ai_allowance_path(@household), params: { setting: "unlimited", amount: "20" }
    assert_equal [ nil, true ], [ @household.reload.ai_allowance_micros, @household.ai_allowance_unlimited ]

    patch admin_household_ai_allowance_path(@household), params: { setting: "default" }
    assert_equal [ nil, false ], [ @household.reload.ai_allowance_micros, @household.ai_allowance_unlimited ]

    details = AdminAction.where(action: "ai_allowance_changed", household: @household).order(:id).map(&:details)
    assert_equal [ { "was" => "default", "now" => 20_000_000 }, { "was" => 20_000_000, "now" => "unlimited" },
                   { "was" => "unlimited", "now" => "default" } ], details

    follow_redirect!
    assert_select "#admin_history", text: /Changed the AI allowance from \$20\.00 a month to unlimited/
  end

  test "an amount is needed for a household's own allowance" do
    sign_in @admin
    patch admin_household_ai_allowance_path(@household), params: { setting: "custom", amount: "" }
    assert_match "Allowance not saved", flash[:alert]
    assert_nil @household.reload.ai_allowance_micros
    assert_equal 0, AdminAction.where(action: "ai_allowance_changed").count
  end

  test "the admin household page shows its AI usage this month, recent months, and the allowance" do
    AiLimit.change!(admin: @admin, default_household_allowance_micros: 10_000_000)
    usage(@household, 2_500_000)
    usage(@household, 1_000_000, at: Time.current.utc.beginning_of_month - 1.day)
    sign_in @admin

    get admin_household_path(@household)
    assert_select "#admin_ai_usage", text: /This month\s*\$2\.50 · 1 call.*\$10\.00 \(default\).*25%/m
    assert_select "#admin_ai_usage tbody tr", count: 6
    assert_select "#admin_ai_usage input[type=radio][name=setting][value=default][checked]"
  end

  test "viewing the app as a household admin can't change its allowance from their side" do
    sign_in @admin
    post admin_user_impersonation_path(users(:one)) # alice, owner of household one

    patch household_path, params: { household: { ai_allowance_micros: 0, ai_allowance_unlimited: true } }
    assert_match "Read-only while viewing as", flash[:alert]
    assert_equal [ nil, false ], [ @household.reload.ai_allowance_micros, @household.ai_allowance_unlimited ]

    # The admin pages stay the admin's own (Admin::BaseController): a change
    # made there meanwhile is the admin's, and is recorded as theirs.
    patch admin_household_ai_allowance_path(@household), params: { setting: "custom", amount: "5" }
    assert_equal 5_000_000, @household.reload.ai_allowance_micros
    assert_equal @admin, AdminAction.where(action: "ai_allowance_changed").sole.admin
  end

  test "household admins can't set their own allowance" do
    sign_in users(:one)
    patch household_path, params: { household: { ai_allowance_micros: 0, ai_allowance_unlimited: true } }
    assert_equal [ nil, false ], [ @household.reload.ai_allowance_micros, @household.ai_allowance_unlimited ]
  end
end
