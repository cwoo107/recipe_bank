require "test_helper"
require "minitest/mock"

# The Help & support form (/support) — SupportRequestsController.
class SupportRequestsTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    @alice = users(:one) # owner of household one
  end

  def valid_params(**overrides)
    { support_request: { topic: "help", subject: "Adding a member", message: "How do I add my partner to the household?" }.merge(overrides) }
  end

  def submit(**overrides)
    post support_requests_path, params: valid_params(**overrides)
  end

  # The rate limit's store is the (null, in tests) cache; this swaps in a
  # real one for the block.
  def with_rate_limit_store(&block)
    store = ActiveSupport::Cache::MemoryStore.new
    SupportRequestsController.cache_store.stub(:increment, ->(*args, **options) { store.increment(*args, **options) }, &block)
  end

  test "signed in: saves the request from the session and emails the inbox" do
    sign_in @alice
    get new_support_request_path, headers: { "Referer" => "http://www.example.com/meals?week=2" }
    assert_response :success
    assert_select "#support_request_email[disabled][value=?]", "alice@example.com"
    assert_select "input[name=website]", count: 0, message: "no honeypot for accounts"
    assert_select "input[name='support_request[page_path]'][value='/meals']"

    assert_difference "SupportRequest.count", 1 do
      assert_enqueued_emails 1 do
        submit(page_path: "/meals", email: "someone-else@example.com", user_id: users(:three).id, household_id: households(:two).id)
      end
    end
    assert_redirected_to sent_support_requests_path

    request = SupportRequest.last
    assert_equal [ @alice, households(:one), "alice@example.com", "help", "/meals", "web" ],
                 [ request.user, request.household, request.email, request.topic, request.page_path, request.source ]

    follow_redirect!
    assert_select "#support_sent", text: /Your message was sent.*alice@example.com/m

    perform_enqueued_jobs
    email = ActionMailer::Base.deliveries.last
    assert_equal [ MarketingHelper::SUPPORT_EMAIL ], email.to
    assert_equal [ "alice@example.com" ], email.reply_to
    assert_equal "[Help] Adding a member", email.subject
  end

  test "each topic is accepted and prefixes the email's subject" do
    sign_in @alice
    SupportRequest::TOPICS.each_key do |topic|
      assert_enqueued_emails 1 do
        submit(topic:, subject: "About #{topic}")
      end
      assert_equal topic, SupportRequest.last.topic
    end

    perform_enqueued_jobs
    subjects = ActionMailer::Base.deliveries.map(&:subject)
    assert_equal [ "[Help] About help", "[Billing] About billing", "[Bug] About bug",
                   "[Feature request] About feature", "[Other] About other" ], subjects
  end

  test "a bug report keeps its two extra answers" do
    sign_in @alice
    submit(topic: "bug", what_they_were_doing: "Dragging a meal", what_they_expected: "It to move")
    assert_equal [ "Dragging a meal", "It to move" ], SupportRequest.last.slice(:what_they_were_doing, :what_they_expected).values
  end

  test "requests from the native app wrapper are marked as such" do
    sign_in @alice
    post support_requests_path, params: valid_params, headers: { "User-Agent" => "Mozilla/5.0 Ruby Native iOS/5.2" }
    assert_equal [ "native", "Mozilla/5.0 Ruby Native iOS/5.2" ], [ SupportRequest.last.source, SupportRequest.last.user_agent ]
  end

  test "the link can preselect a topic, and the bug prompts are in the form" do
    get new_support_request_path(topic: "bug")
    assert_select "input[type=radio][name='support_request[topic]'][value=bug][checked]"
    assert_select "#support_bug_fields textarea[name='support_request[what_they_were_doing]']"
    assert_select "#support_bug_fields textarea[name='support_request[what_they_expected]']"

    get new_support_request_path(topic: "nonsense")
    assert_select "input[type=radio][checked]", count: 0
  end

  test "signed out: email is required, and the marketing layout is used" do
    get new_support_request_path
    assert_response :success
    assert_select "input[type=email][name='support_request[email]'][required]"
    assert_select "input[name=website]"

    assert_no_difference "SupportRequest.count" do
      assert_no_enqueued_emails { submit(email: "") }
    end
    assert_response :unprocessable_entity
    assert_select "#support_request_errors", text: /Email can't be blank/

    assert_difference "SupportRequest.count", 1 do
      assert_enqueued_emails(1) { submit(email: " Visitor@Example.com ") }
    end
    request = SupportRequest.last
    assert_equal [ nil, nil, "visitor@example.com" ], [ request.user, request.household, request.email ]
    follow_redirect!
    assert_select "#support_sent", text: /visitor@example.com/
  end

  test "signed out: a filled-in honeypot is thanked and thrown away" do
    assert_no_difference "SupportRequest.count" do
      assert_no_enqueued_emails do
        post support_requests_path, params: valid_params(email: "bot@example.com").merge(website: "http://spam.example")
      end
    end
    assert_redirected_to sent_support_requests_path
  end

  test "validation errors re-render the form with what they typed" do
    sign_in @alice
    assert_no_difference "SupportRequest.count" do
      submit(topic: "bug", subject: "", message: "Short", what_they_were_doing: "Printing the week")
    end
    assert_response :unprocessable_entity
    assert_select "#support_request_errors", text: /Subject can't be blank/
    assert_select "#support_request_errors", text: /Message is too short/
    assert_select "textarea[name='support_request[message]']", text: "Short"
    assert_select "textarea[name='support_request[what_they_were_doing]']", text: "Printing the week"
    assert_select "input[type=radio][value=bug][checked]"
  end

  test "an unknown topic isn't accepted" do
    sign_in @alice
    assert_no_difference("SupportRequest.count") { submit(topic: "sales") }
    assert_response :unprocessable_entity
  end

  test "visitors are rate limited more tightly than accounts" do
    with_rate_limit_store do
      3.times { submit(email: "visitor@example.com") }
      assert_no_difference("SupportRequest.count") { submit(email: "visitor@example.com") }
      assert_redirected_to new_support_request_path
      assert_match "please wait a few minutes", flash[:alert]

      sign_in @alice
      assert_difference("SupportRequest.count", 10) { 10.times { submit } }
      assert_no_difference("SupportRequest.count") { submit }
      assert_redirected_to new_support_request_path
    end
  end

  test "staff viewing as someone can see the form but not send it as them" do
    admin = users(:three).tap { |user| user.update!(app_admin: true) }
    sign_in admin
    post admin_user_impersonation_path(@alice)

    get new_support_request_path
    assert_response :success
    assert_select "#support_request_email[value=?]", "alice@example.com"
    assert_select "input[type=submit][disabled]"

    assert_no_difference "SupportRequest.count" do
      assert_no_enqueued_emails { submit }
    end
    assert_match "Read-only while viewing as alice@example.com", flash[:alert]
  end

  test "reachable without a household" do
    user = User.create!(email: "new@example.com", password: "password123", skip_household_provisioning: true)
    sign_in user

    get dashboard_path
    assert_redirected_to household_setup_path

    get new_support_request_path
    assert_response :success

    assert_difference("SupportRequest.count", 1) { submit }
    request = SupportRequest.last
    assert_equal [ user, nil ], [ request.user, request.household ]
  end

  test "the welcome page links to support" do
    sign_in User.create!(email: "new@example.com", password: "password123", skip_household_provisioning: true)
    get household_setup_path
    assert_select "footer a[href=?]", new_support_request_path, text: "Help & support"
  end

  test "reachable with a lapsed subscription" do
    households(:one).update!(trial_ends_at: 1.day.ago)
    sign_in @alice

    get dashboard_path
    assert_redirected_to household_path(anchor: "billing")

    get new_support_request_path
    assert_response :success

    assert_difference("SupportRequest.count", 1) { submit(topic: "billing") }
    assert_redirected_to sent_support_requests_path
  end

  test "the app navigation links to support, desktop menu, mobile menu and footer" do
    sign_in @alice
    get dashboard_path
    assert_select "[data-dropdown-target=menu] a[href=?]", new_support_request_path, text: "Help & support"
    assert_select "[data-mobile-menu-target=menu] a[href=?]", new_support_request_path, text: "Help & support"
    assert_select "footer a[href=?]", new_support_request_path, text: "Help & support"
  end

  test "the marketing footer links to support" do
    get pricing_path
    assert_select "footer a[href=?]", new_support_request_path, text: "Help & support"
  end
end
