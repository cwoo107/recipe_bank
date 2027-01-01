# Whether they've asked for our news and tips emails: a checkbox on the
# sign-up form and in Account settings, unticked unless they tick it. Kept
# as the time they said yes, so there's a record of when.
#
# Account emails (password resets, trial reminders, payment problems) go to
# everyone and don't look at this.
module User::MarketingOptIn
  extend ActiveSupport::Concern

  included do
    scope :marketing_opted_in, -> { where.not(marketing_opted_in_at: nil) }
  end

  def marketing_opt_in
    marketing_opted_in_at.present?
  end
  alias_method :marketing_opt_in?, :marketing_opt_in

  # Takes what a checkbox sends. Ticking it again keeps the original time.
  def marketing_opt_in=(value)
    opted_in = ActiveModel::Type::Boolean.new.cast(value)
    self.marketing_opted_in_at = opted_in ? (marketing_opted_in_at || Time.current) : nil
  end
end
