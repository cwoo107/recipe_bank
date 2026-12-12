# Stripe is optional: with none of these set the app runs as before, and the
# checkout and portal buttons just say payments aren't available yet
# (StripeBilling.configured?). Nothing here is read with ENV.fetch, so a
# missing key never stops the app from booting.
#
#   STRIPE_SECRET_KEY      sk_test_… / sk_live_…
#   STRIPE_WEBHOOK_SECRET  whsec_… (from the webhook endpoint in the Dashboard)
#   STRIPE_PRICE_MONTHLY   price_… for $5 / month
#   STRIPE_PRICE_ANNUAL    price_… for $52 / year
#
# Tests ignore these (dotenv loads .env there too): Stripe starts unconfigured
# and a test turns it on with StripeTestHelper#with_stripe_configured, so no
# test can reach the real sandbox.
stripe_env = Rails.env.test? ? {} : ENV
Rails.application.config.x.stripe = ActiveSupport::OrderedOptions.new.merge!(
  secret_key:     stripe_env["STRIPE_SECRET_KEY"].presence,
  webhook_secret: stripe_env["STRIPE_WEBHOOK_SECRET"].presence,
  prices: {
    "monthly" => stripe_env["STRIPE_PRICE_MONTHLY"].presence,
    "annual"  => stripe_env["STRIPE_PRICE_ANNUAL"].presence
  }
)

Stripe.api_key = Rails.application.config.x.stripe.secret_key
