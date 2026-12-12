module AdminHelper
  BILLING_STATE_LABELS = {
    "comped"        => [ "Comped",        "bg-seafoam-100 text-seafoam-800 dark:bg-seafoam-900/30 dark:text-seafoam-300" ],
    "paying"        => [ "Paying",        "bg-sage-100 text-sage-800 dark:bg-white/10 dark:text-sage-100" ],
    "on_trial"      => [ "On trial",      "bg-honey-100 text-honey-800 dark:bg-honey-900/30 dark:text-honey-300" ],
    "trial_expired" => [ "Trial ended",   "bg-dusty-rose-100 text-dusty-rose-800 dark:bg-dusty-rose-900/30 dark:text-dusty-rose-300" ],
    "lapsed"        => [ "Lapsed",        "bg-gray-100 text-gray-700 dark:bg-white/10 dark:text-gray-300" ]
  }.freeze

  def billing_state_label(state) = BILLING_STATE_LABELS.fetch(state).first

  def billing_state_badge(household)
    label, classes = BILLING_STATE_LABELS.fetch(household.billing_state)
    tag.span(label, class: "inline-flex rounded-full px-2 py-0.5 text-xs font-medium #{classes}")
  end

  # Links into the Stripe Dashboard, in whichever mode the app's key is for.
  def stripe_dashboard_url(kind, id)
    mode = ENV["STRIPE_SECRET_KEY"].to_s.start_with?("sk_live") ? "" : "test/"
    "https://dashboard.stripe.com/#{mode}#{kind}/#{id}"
  end

  # An estimated AI cost (micro-dollars, AiUsage#cost_micros) in dollars —
  # to a hundredth of a cent under a dollar, where single calls live.
  def ai_dollars(micros)
    return "—" if micros.nil?

    number_to_currency(BigDecimal(micros) / 1_000_000, precision: micros.positive? && micros < 1_000_000 ? 4 : 2)
  end

  # A monthly limit in dollars, or "none".
  def ai_limit_dollars(micros) = micros.nil? ? "none" : ai_dollars(micros)

  # A limit as a form field's value: "5", "2.5", or blank for none.
  def ai_dollars_field(micros)
    micros && number_with_precision(BigDecimal(micros) / 1_000_000, precision: 6, strip_insignificant_zeros: true)
  end

  # "Extended trial from Oct 1 to Oct 15" and the like, for the audit list.
  def admin_action_summary(action)
    from, to = action.details.values_at("from", "to").map { |time| time && l(Time.zone.parse(time).to_date, format: :long) }

    case action.action
    when "extend_trial" then "Extended the trial from #{from} to #{to}"
    when "comp"         then to ? "Gave free access until #{to}" : "Ended free access"
    when "impersonation_started" then "Viewed the app as #{action.user&.email || 'a deleted user'}"
    when "impersonation_ended"
      ended = { "timed_out" => " (timed out)", "signed_out" => " (signed out)" }[action.details["reason"]]
      "Stopped viewing as #{action.user&.email || 'a deleted user'}#{ended}"
    when "ai_limits_changed"
      labels = { "default_household_allowance_micros" => "default household AI allowance",
                 "monthly_ceiling_micros" => "app-wide AI ceiling" }
      action.details.slice(*labels.keys).map do |key, change|
        "Changed the #{labels[key]} from #{ai_limit_dollars(change['was'])} to #{ai_limit_dollars(change['now'])}"
      end.join("; ")
    when "ai_allowance_changed"
      shown = ->(value) { value.is_a?(Integer) ? "#{ai_dollars(value)} a month" : value }
      "Changed the AI allowance from #{shown.(action.details['was'])} to #{shown.(action.details['now'])}"
    else action.action.humanize
    end
  end

  # "Owner", "Admin", "Limited", or "No household".
  def admin_user_role(user)
    if user.owned_household then "Owner"
    elsif user.household_membership then user.household_membership.role.humanize
    else "No household"
    end
  end

  # How they sign in: "Password", "Google", "Apple" — Google / Apple
  # sign-ups have no password of their own until they set one.
  def admin_sign_in_methods(user)
    methods = user.identities.map { |identity| Admin::UsersController::SIGN_IN_FILTERS[identity.provider] }
    methods.unshift("Password") unless user.awaiting_first_password?
    methods.compact
  end

  # A job's status, colored by whether it went wrong.
  def admin_status_badge(status)
    classes =
      case status
      when "failed" then "bg-dusty-rose-100 text-dusty-rose-800 dark:bg-dusty-rose-900/30 dark:text-dusty-rose-300"
      when "completed", "applied" then "bg-sage-100 text-sage-800 dark:bg-white/10 dark:text-sage-100"
      else "bg-gray-100 text-gray-700 dark:bg-white/10 dark:text-gray-300"
      end
    tag.span(status.to_s.humanize, class: "inline-flex rounded-full px-2 py-0.5 text-xs font-medium #{classes}")
  end

  # A support request's "Open" / "Resolved" pill.
  def support_request_status_badge(support_request)
    if support_request.resolved?
      tag.span("Resolved", class: "inline-flex rounded-full bg-sage-100 px-2 py-0.5 text-xs font-medium text-sage-800 dark:bg-white/10 dark:text-sage-100")
    else
      tag.span("Open", class: "inline-flex rounded-full bg-honey-100 px-2 py-0.5 text-xs font-medium text-honey-800 dark:bg-honey-900/30 dark:text-honey-300")
    end
  end

  # The admin navbar's "Support" link, with how many requests are still open.
  def admin_support_nav_label
    open_count = SupportRequest.unresolved.count
    return "Support" if open_count.zero?

    safe_join([ "Support ", tag.span(open_count, id: "admin_support_open_count",
                                                 class: "ml-1 inline-flex rounded-full bg-white/20 px-1.5 text-xs font-semibold text-white") ])
  end

  # Households' copies of a template's chores are their own (ChoreTemplate),
  # so deleting it only takes it out of the library — say so before it goes.
  def delete_chore_template_confirmation(template)
    "Delete the \"#{template.name_was}\" template? It comes out of the library, but households that already " \
      "added it keep their chores — those are their own copies and won't change."
  end
end
