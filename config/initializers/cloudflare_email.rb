require "delivery_methods/cloudflare_delivery"

# Makes `config.action_mailer.delivery_method = :cloudflare` available
# (used in config/environments/production.rb).
ActiveSupport.on_load(:action_mailer) do
  add_delivery_method :cloudflare, CloudflareDelivery,
                      account_id: ENV["CLOUDFLARE_ACCOUNT_ID"],
                      api_token: ENV["CLOUDFLARE_EMAIL_API_TOKEN"]
end
