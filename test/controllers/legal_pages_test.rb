require "test_helper"

# Terms, Privacy and Refunds: public pages, linked from the footer, sign-up
# and the plan chooser.
class LegalPagesTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  test "the legal pages are public and give the support address" do
    { terms_path => "Terms of Service", privacy_path => "Privacy Policy", refunds_path => "Refund Policy" }.each do |path, title|
      get path
      assert_response :success, path
      assert_select "h1", title
      assert_select "a[href=?]", "mailto:#{MarketingHelper::SUPPORT_EMAIL}"
    end
  end

  test "the marketing footer links to all three" do
    get pricing_path
    assert_select "footer" do
      [ terms_path, privacy_path, refunds_path ].each { |path| assert_select "a[href=?]", path }
    end
  end

  test "a locked-out household can still read them" do
    households(:one).update!(trial_ends_at: 1.day.ago)
    sign_in users(:one)

    get refunds_path
    assert_response :success
  end

  test "the plan chooser says plans renew and links the terms and refund policy" do
    households(:one).update!(trial_ends_at: 1.day.ago)
    sign_in users(:one)

    get household_path
    assert_select "#billing" do
      assert_select "p", /renew automatically/
      assert_select "a[href=?]", terms_path
      assert_select "a[href=?]", refunds_path
    end
  end

  test "sign-up links the terms and privacy policy" do
    was_open = Rails.application.config.x.registrations_open
    Rails.application.config.x.registrations_open = true
    get new_user_registration_path
    assert_select "a[href=?]", terms_path
    assert_select "a[href=?]", privacy_path
  ensure
    Rails.application.config.x.registrations_open = was_open
  end
end
