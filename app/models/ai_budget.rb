# The one doorway for every Claude API call: checks the monthly AI limits
# before the call, makes it (the block), records what it cost (AiUsage), and
# hands the response back unchanged.
#
#   budget = AiBudget.for(household: current_household, user: current_user)
#   response = budget.spend(feature: :recipe_import, model: MODEL) do
#     client.messages.create(model: MODEL, ...)
#   end
#
# household: and user: are who the call is for — either can be nil (staff
# work, rake tasks): then only the app-wide ceiling applies, and the row is
# recorded unattributed. feature: must be one of AiUsage::FEATURES (adding
# a feature is adding its key there). model: is the model id requested; the
# row records the model the response names, falling back to this one.
#
# #spend raises AiBudget::LimitReached, without calling, when a limit is
# already used up; the error says which (#scope: :household or :app), when
# it resets (#resets_at), and what to tell the user (#user_message).
# User-facing features check first with #limit_reached / #available? so no
# job is queued that can't run.
#
# Limits (AiLimit, Household#ai_allowance_*), in micro-dollars a calendar
# month (UTC):
#   - each household's allowance — its own override if it has one (an
#     amount, or unlimited), otherwise the default; none means unlimited;
#   - an app-wide ceiling across all households; none means no ceiling.
# They're soft by one call: usage is checked before a call, so the call in
# flight can take a household (or the app) past its limit.
#
# Recording never fails a call that succeeded: a ledger error is logged and
# the response still returned. If the block raises, nothing is recorded —
# there's no response, so no usage to record.
#
# Every Claude call goes through here (test/models/ai_budget_doorway_test.rb
# fails when one doesn't): write the `messages.create` (or stream) call as
# the first line inside the #spend block.
class AiBudget
  # A monthly limit is used up. scope: :household (this household's
  # allowance) or :app (the app-wide ceiling); resets_at: when the month
  # turns over (UTC).
  class LimitReached < StandardError
    attr_reader :scope, :resets_at

    def initialize(scope:, resets_at:)
      @scope = scope
      @resets_at = resets_at
      super(user_message)
    end

    # Plain words for the person who asked; no amounts. Features add what
    # can still be done by hand.
    def user_message
      reset = resets_at.utc.to_date.strftime("%B %-d")
      if scope == :household
        "Your household has used this month's AI allowance. It resets on #{reset}."
      else
        "AI features are paused until #{reset}."
      end
    end
  end

  def self.for(household:, user: nil) = new(household:, user:)

  attr_reader :household, :user

  def initialize(household:, user: nil)
    @household = household
    @user = user
  end

  def spend(feature:, model:)
    feature = feature.to_s
    raise ArgumentError, "unknown AI feature #{feature.inspect} (see AiUsage::FEATURES)" unless AiUsage::FEATURES.include?(feature)

    if (limit = limit_reached)
      raise limit
    end

    response = yield
    record(response, feature:, model:)
    response
  end

  # The limit that's used up, as the error #spend would raise, or nil.
  # Household first: if both are, it's the household's own allowance that
  # matters to them. Read fresh each time (one budget can see several calls
  # through), in one to three indexed queries.
  def limit_reached
    limits = AiLimit.current
    month = AiUsage.month
    allowance = household_allowance_micros(limits)
    ceiling = limits.monthly_ceiling_micros

    if allowance && household_spent_micros(month) >= allowance
      LimitReached.new(scope: :household, resets_at: month.end)
    elsif ceiling && AiUsage.in_month(month).cost_micros >= ceiling
      LimitReached.new(scope: :app, resets_at: month.end)
    end
  end

  def available? = limit_reached.nil?

  # This household's monthly allowance in micro-dollars, or nil when it's
  # unlimited (or there's no household).
  def household_allowance_micros(limits = AiLimit.current)
    household && self.class.allowance_micros(household, default: limits.default_household_allowance_micros)
  end

  # A household's allowance given the default — its override wins, even
  # when the override is "unlimited".
  def self.allowance_micros(household, default:)
    return nil if household.ai_allowance_unlimited?

    household.ai_allowance_micros || default
  end

  def household_spent_micros(month = AiUsage.month)
    household ? AiUsage.where(household:).in_month(month).cost_micros : 0
  end

  # Roughly how much of the allowance is used this month (0–100), or nil
  # when it's unlimited.
  def percent_used
    allowance = household_allowance_micros
    return nil unless allowance
    return 100 if allowance.zero?

    [ (household_spent_micros * 100.0 / allowance).round, 100 ].min
  end

  def resets_at = AiUsage.month.end

  private

  # A savepoint, so a failed insert can't spoil a surrounding transaction
  # (PostgreSQL aborts the whole transaction on an error otherwise).
  def record(response, feature:, model:)
    usage = response.try(:usage)
    unless usage
      Rails.logger.warn "AiBudget: #{feature} response has no usage; nothing recorded"
      return
    end

    AiUsage.transaction(requires_new: true) do
      AiUsage.record!(household:, user:, feature:, model: response.try(:model).to_s.presence || model, usage:)
    end
  rescue StandardError => e
    Rails.logger.error "AiBudget: couldn't record #{feature} usage (#{e.class}: #{e.message})"
  end
end
