require Rails.root.join("lib/omniauth/strategies/microsoft_calendar")

# Connecting a calendar by signing in to Google or Microsoft
# (CalendarAuthorizationsController). Google uses the same keys as Sign in
# with Google; the difference is what it's asked for. Apple isn't here because
# it has no sign-in that gives access to a calendar.
#
# In its own file so it's loaded before devise.rb, which sets the providers up.
module CalendarSignIn
  GOOGLE_SCOPE = "https://www.googleapis.com/auth/calendar.events.readonly"

  # Keyed by CalendarSource#provider.
  PROVIDERS = {
    "google"  => { strategy: "google_calendar",    keys: %w[GOOGLE_CLIENT_ID GOOGLE_CLIENT_SECRET] },
    "outlook" => { strategy: "microsoft_calendar", keys: %w[MICROSOFT_CLIENT_ID MICROSOFT_CLIENT_SECRET] }
  }.freeze

  def self.enabled_providers
    PROVIDERS.keys.select { |provider| PROVIDERS[provider][:keys].all? { |key| ENV[key].present? } }
  end

  # "google" for OmniAuth's "google_calendar"; nil for the app's own sign-ins.
  def self.provider_for(strategy)
    PROVIDERS.find { |_, config| config[:strategy] == strategy.to_s }&.first
  end

  def self.authorize_path(provider)
    "/users/auth/#{PROVIDERS.fetch(provider)[:strategy]}"
  end
end
