# One calendar month (UTC) of the AI ledger (AiUsage) for the admin AI
# usage page: the total, a breakdown by feature, and households ranked by
# what they cost — all aggregated in SQL. Costs are estimates (AiPriceList).
class AiUsageReport
  PER_PAGE = 25

  Total       = Data.define(:cost_micros, :calls)
  FeatureRow  = Data.define(:feature, :cost_micros, :calls, :input_tokens, :output_tokens)
  HouseholdRow = Data.define(:household, :cost_micros, :calls, :allowance_micros) do
    # Of its allowance, 0–100+ (it can go over by the call in flight), or
    # nil when unlimited.
    def percent_used
      return nil unless allowance_micros
      return 100 if allowance_micros.zero?

      (cost_micros * 100.0 / allowance_micros).round
    end
  end

  # The start of the month `param` names ("2026-11"), or of this month
  # when it's blank, not a month, or in the future.
  def self.month_start(param)
    this_month = Time.current.utc.beginning_of_month
    [ Time.utc(*param.to_s.split("-").map { |part| Integer(part, 10) }.first(2)), this_month ].min
  rescue ArgumentError, TypeError
    this_month
  end

  # A household's recent months, newest first: [month start, Total] pairs.
  def self.household_months(household, count: 6)
    start = Time.current.utc.beginning_of_month
    Array.new(count) do |ago|
      month = AiUsage.month(start - ago.months)
      [ month.begin, total_of(AiUsage.where(household:).in_month(month)) ]
    end
  end

  def self.total_of(scope)
    cost, calls = scope.pick(Arel.sql("COALESCE(SUM(cost_micros), 0)"), Arel.sql("COUNT(*)"))
    Total.new(cost_micros: cost.to_i, calls: calls.to_i)
  end

  attr_reader :month, :limits

  def initialize(month_start, limits: AiLimit.current)
    @month = AiUsage.month(month_start)
    @limits = limits
  end

  def month_start = month.begin
  def current_month? = month.cover?(Time.current)
  def previous_month = month_start.prev_month
  def next_month = (month_start.next_month unless current_month?)

  def total
    @total ||= self.class.total_of(scope)
  end

  # Of the app-wide ceiling, 0–100+, or nil when there's none.
  def ceiling_percent_used
    ceiling = limits.monthly_ceiling_micros
    return nil unless ceiling
    return 100 if ceiling.zero?

    (total.cost_micros * 100.0 / ceiling).round
  end

  # Calls made for no household (staff work, rake tasks).
  def unattributed = self.class.total_of(scope.where(household_id: nil))

  def by_feature
    scope.group(:feature)
         .order(Arel.sql("COALESCE(SUM(cost_micros), 0) DESC"), :feature)
         .pluck(:feature, Arel.sql("COALESCE(SUM(cost_micros), 0)"), Arel.sql("COUNT(*)"),
                Arel.sql("SUM(input_tokens)"), Arel.sql("SUM(output_tokens)"))
         .map { |feature, cost, calls, input, output| FeatureRow.new(feature:, cost_micros: cost.to_i, calls:, input_tokens: input.to_i, output_tokens: output.to_i) }
  end

  # One page of households with usage this month, most expensive first, and
  # whether there's another page. Two queries, however long the page.
  def households(page:, per_page: PER_PAGE)
    rows = scope.where.not(household_id: nil).group(:household_id)
                .order(Arel.sql("COALESCE(SUM(cost_micros), 0) DESC"), :household_id)
                .offset((page - 1) * per_page).limit(per_page + 1) # one extra tells us there's a next page
                .pluck(:household_id, Arel.sql("COALESCE(SUM(cost_micros), 0)"), Arel.sql("COUNT(*)"))
    by_id = Household.where(id: rows.first(per_page).map(&:first)).index_by(&:id)

    page_rows = rows.first(per_page).filter_map do |household_id, cost, calls|
      household = by_id[household_id] or next
      HouseholdRow.new(household:, cost_micros: cost.to_i, calls:,
                       allowance_micros: AiBudget.allowance_micros(household, default: limits.default_household_allowance_micros))
    end
    [ page_rows, rows.size > per_page ]
  end

  private

  def scope = AiUsage.in_month(month)
end
