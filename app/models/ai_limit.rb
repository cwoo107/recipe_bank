# The app-wide monthly AI limits, set by app admins on the AI usage page:
#
#   default_household_allowance_micros — what every household may spend a
#     month, unless its own allowance overrides it (Household
#     ai_allowance_micros / ai_allowance_unlimited); nil means unlimited.
#   monthly_ceiling_micros — a safety stop across all households together;
#     nil means none.
#
# Amounts are micro-dollars, like AiUsage#cost_micros. One row at most, with
# a fixed id, created the first time an admin saves; until then (and after
# a deploy) there are no limits. See AiBudget for how they're applied.
class AiLimit < ApplicationRecord
  SINGLETON_ID = 1

  validates :default_household_allowance_micros, :monthly_ceiling_micros,
            numericality: { only_integer: true, greater_than_or_equal_to: 0 }, allow_nil: true

  # The saved limits, or an unsaved blank row (no limits) — reading never
  # creates the row.
  def self.current
    find_by(id: SINGLETON_ID) || new(id: SINGLETON_ID)
  end

  # Saves new values (micro-dollars or nil), creating the row if need be,
  # and notes the change in the admin audit trail (AdminAction) — these are
  # money controls. Two admins saving the first values at once can't make
  # two rows: the loser of the insert tries again as an update.
  def self.change!(admin:, **attributes)
    attempts = 0
    begin
      transaction do
        limits = current
        limits.assign_attributes(attributes)
        changes = limits.changes.slice("default_household_allowance_micros", "monthly_ceiling_micros")
        limits.save!

        if changes.any?
          AdminAction.record!(admin:, household: nil, action: "ai_limits_changed",
                              details: changes.transform_values { |was, now| { "was" => was, "now" => now } })
        end
        limits
      end
    rescue ActiveRecord::RecordNotUnique
      attempts += 1
      retry if attempts == 1
      raise
    end
  end

  # Dollars as typed into an admin form ("5", "2.50", "") as micro-dollars,
  # nil when blank. Raises ArgumentError when it isn't a non-negative amount.
  def self.micros_from_dollars(value)
    text = value.to_s.strip.delete_prefix("$").delete(",")
    return nil if text.empty?

    amount = BigDecimal(text, exception: false)
    raise ArgumentError, "#{value.inspect} isn't an amount in dollars" unless amount&.finite?
    raise ArgumentError, "amounts can't be negative" if amount.negative?

    (amount * 1_000_000).round.to_i
  end
end
