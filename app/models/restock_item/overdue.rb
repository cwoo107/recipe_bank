# The household's items last bought 30 or more days ago, in three periods by
# how long it's been, each oldest first. Leaves out items checked in this week
# (RestockItem#checked_this_week?) and items never bought. One marked Restock in
# an earlier week is included: it's still waiting to be bought. Dates are the
# household's (Time.zone, set per request).
class RestockItem::Overdue
  # One column: the items last bought `days` or more ago, up to the next period.
  Period = Data.define(:days, :items)

  PERIOD_DAYS = [ 30, 60, RestockItem::STALE_AFTER.in_days.to_i ].freeze

  def initialize(household)
    @household = household
  end

  def periods
    @periods ||= PERIOD_DAYS.map { |days| Period.new(days:, items: items_by_period.fetch(days, [])) }
  end

  # The last column, which the checklist's "N items haven't been restocked"
  # line counts and links to.
  def stale_items = periods.last.items

  def empty? = items.empty?

  private

  attr_reader :household

  def items_by_period
    @items_by_period ||= items.group_by do |item|
      PERIOD_DAYS.reverse.find { |days| item.days_since_restocked >= days }
    end
  end

  def items
    @items ||= household.restock_items
                        .where(last_restocked: ..(Date.current - PERIOD_DAYS.first))
                        .includes(:restock_category)
                        .order(:last_restocked, :name)
                        .reject(&:checked_this_week?)
  end
end
