require "omniauth-oauth2"

module OmniAuth
  module Strategies
    # Signing in to a Microsoft account (Outlook.com or Microsoft 365) to
    # connect its calendar. Set up in initializers/devise.rb.
    class MicrosoftCalendar < OmniAuth::Strategies::OAuth2
      PROFILE_URL = "https://graph.microsoft.com/v1.0/me?$select=id,displayName,mail,userPrincipalName".freeze

      option :name, "microsoft_calendar"
      option :client_options,
             site: "https://login.microsoftonline.com",
             authorize_url: "/common/oauth2/v2.0/authorize",
             token_url: "/common/oauth2/v2.0/token"

      uid { raw_info["id"] }

      info do
        { name: raw_info["displayName"], email: raw_info["mail"].presence || raw_info["userPrincipalName"] }
      end

      def raw_info
        @raw_info ||= access_token.get(PROFILE_URL).parsed
      end

      # Without the query string: it has to match the registered address
      # exactly, and on the way back it would carry the code and state.
      def callback_url
        options[:redirect_uri] || (full_host + callback_path)
      end
    end
  end
end
