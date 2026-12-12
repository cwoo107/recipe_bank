# A household's own monthly AI allowance, as app admins set it on the admin
# household page: the default (AiLimit) applies, or its own amount, or
# unlimited. See AiBudget for how it's applied.
class Household::AiAllowance
  SETTINGS = %w[default custom unlimited].freeze

  def initialize(household)
    @household = household
  end

  # "default", "custom" or "unlimited".
  def setting
    if @household.ai_allowance_unlimited? then "unlimited"
    elsif @household.ai_allowance_micros then "custom"
    else "default"
    end
  end

  # For the audit trail: "default", "unlimited", or the amount (micro-dollars).
  def to_audit
    setting == "custom" ? @household.ai_allowance_micros : setting
  end

  # setting: one of SETTINGS; micros: the amount, for "custom". Notes the
  # change in the admin audit trail (AdminAction) — it's a money control.
  def change!(setting:, admin:, micros: nil)
    raise ArgumentError, "unknown allowance setting #{setting.inspect}" unless SETTINGS.include?(setting)
    raise ArgumentError, "enter the allowance in dollars" if setting == "custom" && micros.nil?

    was = to_audit
    @household.transaction do
      @household.update!(ai_allowance_unlimited: setting == "unlimited",
                         ai_allowance_micros: (micros if setting == "custom"))
      now = to_audit
      if now != was
        AdminAction.record!(admin:, household: @household, action: "ai_allowance_changed",
                            details: { "was" => was, "now" => now })
      end
    end
  end
end
