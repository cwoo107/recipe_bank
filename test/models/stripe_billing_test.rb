require "test_helper"
require_relative "../support/stripe_test_helper"

class StripeBillingTest < ActiveSupport::TestCase
  include StripeTestHelper
  include ActionMailer::TestHelper

  setup do
    @household = households(:one)
  end

  test "configured only once every key and price is set" do
    assert_not StripeBilling.configured?
    with_stripe_configured { assert StripeBilling.configured? }
  end

  test "checkout creates the customer once and carries the trial's free days" do
    @household.update!(trial_ends_at: 10.days.from_now)
    created = []
    session_params = nil

    with_stripe_configured do
      create_customer = ->(params, opts) { created << [ params, opts ]; Stripe::Customer.construct_from(id: "cus_new") }
      create_session  = ->(params) { session_params = params; Stripe::Checkout::Session.construct_from(id: "cs_1", url: "https://checkout.stripe.com/c/cs_1") }

      Stripe::Customer.stub(:create, create_customer) do
        Stripe::Checkout::Session.stub(:create, create_session) do
          url = StripeBilling.checkout_url(@household, plan: "annual", success_url: "https://app/ok", cancel_url: "https://app/no")
          assert_equal "https://checkout.stripe.com/c/cs_1", url

          StripeBilling.checkout_url(@household, plan: "annual", success_url: "https://app/ok", cancel_url: "https://app/no")
        end
      end
    end

    assert_equal 1, created.size, "the customer is reused the second time"
    assert_equal users(:one).email, created.first.first[:email]
    assert_equal "household-#{@household.id}-customer", created.first.last[:idempotency_key]
    assert_equal "cus_new", @household.reload.stripe_customer_id

    assert_equal "cus_new", session_params[:customer]
    assert_equal [ { price: "price_annual", quantity: 1 } ], session_params[:line_items]
    assert_equal @household.id.to_s, session_params[:client_reference_id]
    assert_equal @household.trial_ends_at.to_i, session_params.dig(:subscription_data, :trial_end)
  end

  test "a trial ending within 48 hours isn't carried into checkout" do
    @household.update!(trial_ends_at: 1.day.from_now, stripe_customer_id: "cus_1")
    session_params = nil

    with_stripe_configured do
      Stripe::Checkout::Session.stub(:create, ->(params) { session_params = params; Stripe::Checkout::Session.construct_from(url: "u") }) do
        StripeBilling.checkout_url(@household, plan: "monthly", success_url: "s", cancel_url: "c")
      end
    end

    assert_nil session_params.dig(:subscription_data, :trial_end)
    assert_equal "price_monthly", session_params[:line_items].first[:price]
  end

  test "sync copies the subscription onto the household" do
    period_end = 1.year.from_now.change(usec: 0)
    subscription = stripe_subscription(status: "active", interval: "year", period_end:)

    Stripe::Subscription.stub(:retrieve, subscription) do
      StripeBilling.sync(@household, "sub_123")
    end

    @household.reload
    assert_equal [ "sub_123", "cus_123", "active", "year" ],
                 [ @household.stripe_subscription_id, @household.stripe_customer_id, @household.subscription_status, @household.plan_interval ]
    assert_equal period_end, @household.current_period_ends_at
    assert_equal "annual", @household.plan
    assert @household.paid?
  end

  test "sync copies when a cancelled subscription stops, and clears it once renewed" do
    ends = 1.year.from_now.change(usec: 0)
    Stripe::Subscription.stub(:retrieve, stripe_subscription(status: "active", cancel_at: ends)) do
      StripeBilling.sync(@household, "sub_123")
    end
    assert_equal ends, @household.reload.cancels_at

    Stripe::Subscription.stub(:retrieve, stripe_subscription(status: "active")) do
      StripeBilling.sync(@household, "sub_123")
    end
    assert_nil @household.reload.cancels_at
  end

  test "a subscription still in its free days counts as paid, not as the app trial" do
    trial_end = 5.days.from_now.change(usec: 0)
    Stripe::Subscription.stub(:retrieve, stripe_subscription(status: "trialing", trial_end:)) do
      StripeBilling.sync(@household, "sub_123")
    end

    @household.reload
    assert_equal trial_end, @household.trial_ends_at
    assert @household.paid?
    assert_not @household.on_trial?
    assert_not @household.needs_plan?
    assert_equal "paying", @household.billing_state
    assert Household.paying.exists?(@household.id)
    assert_nil @household.due_trial_reminder
  end

  test "sync ignores another subscription while the household's own is live, but not once it's ended" do
    @household.update!(stripe_subscription_id: "sub_current", subscription_status: "active")

    Stripe::Subscription.stub(:retrieve, ->(*) { flunk "shouldn't fetch" }) do
      StripeBilling.sync(@household, "sub_old")
    end
    assert_equal "sub_current", @household.reload.stripe_subscription_id

    @household.update!(subscription_status: "canceled")
    Stripe::Subscription.stub(:retrieve, stripe_subscription(id: "sub_new")) do
      StripeBilling.sync(@household, "sub_new")
    end
    assert_equal [ "sub_new", "active" ], [ @household.reload.stripe_subscription_id, @household.subscription_status ]
  end

  test "a completed checkout links its subscription, replacing an ended one" do
    @household.update!(stripe_subscription_id: "sub_old", subscription_status: "canceled")
    session = Stripe::Checkout::Session.construct_from(id: "cs_1", client_reference_id: @household.id.to_s, subscription: "sub_new")

    Stripe::Subscription.stub(:retrieve, stripe_subscription(id: "sub_new")) do
      StripeBilling.handle(stripe_event("checkout.session.completed", session))
    end

    assert_equal [ "sub_new", "active" ], [ @household.reload.stripe_subscription_id, @household.subscription_status ]
  end

  test "a second checkout completed alongside a live subscription is cancelled and refunded" do
    @household.update!(stripe_subscription_id: "sub_current", subscription_status: "active", free_months_banked: 2, launch_offer: true)
    session = Stripe::Checkout::Session.construct_from(id: "cs_2", client_reference_id: @household.id.to_s, subscription: "sub_dup",
                                                       metadata: { free_months_used: "2", launch_discount: "1" })
    duplicate = Stripe::Subscription.construct_from(
      stripe_subscription(id: "sub_dup").to_hash.merge(latest_invoice: { id: "in_dup", object: "invoice", amount_paid: 5200 })
    )
    retrieve = ->(arg) { (arg.is_a?(Hash) ? arg[:id] : arg) == "sub_current" ? stripe_subscription(id: "sub_current") : duplicate }
    payments = Stripe::ListObject.construct_from(object: "list", data: [
      { object: "invoice_payment", payment: { type: "payment_intent", payment_intent: "pi_dup" } }
    ])
    cancelled, refunds, listed = [], [], nil

    with_stripe_configured do
      Stripe::Subscription.stub(:retrieve, retrieve) do
        Stripe::Subscription.stub(:cancel, ->(id) { cancelled << id }) do
          Stripe::InvoicePayment.stub(:list, ->(params) { listed = params; payments }) do
            Stripe::Refund.stub(:create, ->(params, opts) { refunds << [ params, opts ] }) do
              StripeBilling.handle(stripe_event("checkout.session.completed", session))
            end
          end
        end
      end
    end

    assert_equal [ "sub_dup" ], cancelled
    assert_equal({ invoice: "in_dup", status: "paid" }, listed)
    assert_equal [ [ { payment_intent: "pi_dup" }, { idempotency_key: "duplicate-sub_dup-pi_dup" } ] ], refunds
    @household.reload
    assert_equal [ "sub_current", "active" ], [ @household.stripe_subscription_id, @household.subscription_status ]
    assert_equal 2, @household.free_months_banked, "the duplicate's banked months aren't used up"
    assert @household.launch_offer, "the duplicate doesn't use up the launch discount"
  end

  test "a duplicate that started with free days is cancelled with nothing to refund" do
    @household.update!(stripe_subscription_id: "sub_current", subscription_status: "trialing")
    duplicate = Stripe::Subscription.construct_from(
      stripe_subscription(id: "sub_dup", status: "trialing").to_hash.merge(latest_invoice: { id: "in_dup", object: "invoice", amount_paid: 0 })
    )
    retrieve = ->(arg) { (arg.is_a?(Hash) ? arg[:id] : arg) == "sub_current" ? stripe_subscription(id: "sub_current", status: "trialing") : duplicate }
    cancelled = []

    with_stripe_configured do
      Stripe::Subscription.stub(:retrieve, retrieve) do
        Stripe::Subscription.stub(:cancel, ->(id) { cancelled << id }) do
          Stripe::InvoicePayment.stub(:list, ->(*) { flunk "nothing was paid" }) do
            assert_not StripeBilling.link_subscription(@household, "sub_dup")
          end
        end
      end
    end

    assert_equal [ "sub_dup" ], cancelled
    assert_equal "sub_current", @household.reload.stripe_subscription_id
  end

  test "a new checkout replaces a subscription that Stripe says is no longer live" do
    @household.update!(stripe_subscription_id: "sub_old", subscription_status: "unpaid")
    retrieve = ->(id) { id == "sub_old" ? stripe_subscription(id: "sub_old", status: "unpaid") : stripe_subscription(id: "sub_new") }

    Stripe::Subscription.stub(:retrieve, retrieve) do
      Stripe::Subscription.stub(:cancel, ->(*) { flunk "shouldn't cancel" }) do
        assert StripeBilling.link_subscription(@household, "sub_new")
      end
    end

    assert_equal [ "sub_new", "active" ], [ @household.reload.stripe_subscription_id, @household.subscription_status ]
  end

  test "subscription events find the household by subscription, metadata or customer" do
    @household.update!(stripe_customer_id: "cus_123")
    Stripe::Subscription.stub(:retrieve, stripe_subscription(status: "past_due")) do
      StripeBilling.handle(stripe_event("customer.subscription.updated", stripe_subscription(status: "past_due")))
    end
    assert_equal "past_due", @household.reload.subscription_status
    assert @household.access_allowed?, "past due keeps access while Stripe retries"

    Stripe::Subscription.stub(:retrieve, stripe_subscription(status: "canceled")) do
      StripeBilling.handle(stripe_event("customer.subscription.deleted", stripe_subscription(status: "canceled")))
    end
    assert_equal "canceled", @household.reload.subscription_status
    assert_not @household.access_allowed?
    assert @household.needs_plan?
  end

  test "a failed payment emails the owner" do
    @household.update!(stripe_customer_id: "cus_123")
    invoice = Stripe::Invoice.construct_from(id: "in_1", customer: "cus_123")

    assert_emails 1 do
      StripeBilling.handle(stripe_event("invoice.payment_failed", invoice))
    end
    email = ActionMailer::Base.deliveries.last
    assert_equal [ users(:one).email ], email.to
    assert_match "didn't go through", email.subject
  end

  test "an admin can move a Stripe-managed trial" do
    admin = users(:three).tap { |user| user.update!(app_admin: true) }
    @household.update!(stripe_subscription_id: "sub_123", subscription_status: "trialing", trial_ends_at: 3.days.from_now)
    updated = nil
    new_end = (@household.trial_ends_at + 7.days).change(usec: 0)

    with_stripe_configured do
      Stripe::Subscription.stub(:update, ->(id, params) { updated = [ id, params ] }) do
        Stripe::Subscription.stub(:retrieve, stripe_subscription(status: "trialing", trial_end: new_end)) do
          @household.extend_trial!(by: 7.days, admin:)
        end
      end
    end

    assert_equal [ "sub_123", { trial_end: new_end.to_i, proration_behavior: "none" } ], updated
    assert_equal new_end, @household.reload.trial_ends_at
  end

  test "a paying subscription's trial can't be extended" do
    admin = users(:three).tap { |user| user.update!(app_admin: true) }
    @household.update!(stripe_subscription_id: "sub_123", subscription_status: "active")

    assert_not @household.trial_extendable?
    assert_raises(ArgumentError) { @household.extend_trial!(by: 7.days, admin:) }
  end
end
