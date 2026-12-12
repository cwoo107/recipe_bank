require "test_helper"

# The admin support inbox — Admin::SupportRequestsController and
# Admin::SupportRequestResolutionsController.
class AdminSupportRequestsTest < ActionDispatch::IntegrationTest
  setup do
    @admin = users(:three).tap { |user| user.update!(app_admin: true) } # carol, owner of household two
    @bug = SupportRequest.create!(user: users(:one), household: households(:one), email: "alice@example.com", topic: "bug",
                                  subject: "Meals won't drag", message: "Dragging a meal does nothing.",
                                  what_they_were_doing: "Moving dinner", what_they_expected: "It to move",
                                  page_path: "/meals", user_agent: "Mozilla/5.0 Test", created_at: 1.hour.ago)
    @idea = SupportRequest.create!(email: "visitor@example.com", topic: "feature", subject: "Dark <b>mode</b>",
                                   message: "Please add <script>x</script> dark mode.")
    @done = SupportRequest.create!(email: "bob@example.com", user: users(:two), topic: "help", subject: "Sorted",
                                   message: "Never mind, found it.", resolved_at: 1.day.ago, resolved_by: @admin)
  end

  test "the list shows open requests newest first, with a count on the navbar link" do
    sign_in @admin
    get admin_support_requests_path
    assert_response :success

    assert_select "#admin_support_requests tbody tr", count: 2
    assert_select "#admin_support_requests tbody tr:first-child", text: /Dark <b>mode<\/b>.*Request a feature.*visitor@example.com/m
    assert_select "#admin_support_requests tbody tr:last-child a[href=?]", admin_user_path(users(:one))
    assert_select "#admin_support_requests tbody tr:last-child a[href=?]", admin_household_path(households(:one))
    assert_select "#admin_navbar a[href=?]", admin_support_requests_path
    assert_select "#admin_support_open_count", text: "2"
  end

  test "filters by status and topic" do
    sign_in @admin

    get admin_support_requests_path(status: "resolved")
    assert_select "#admin_support_requests tbody tr", count: 1
    assert_select "#admin_support_requests", text: /Sorted/

    get admin_support_requests_path(status: "all")
    assert_select "#admin_support_requests tbody tr", count: 3

    get admin_support_requests_path(status: "all", topic: "bug")
    assert_select "#admin_support_requests tbody tr", count: 1
    assert_select "#admin_support_requests", text: /Meals won't drag/
  end

  test "the list doesn't query per row" do
    5.times do |i|
      SupportRequest.create!(user: users(:one), household: households(:one), email: "alice@example.com",
                             topic: "help", subject: "Question #{i}", message: "A longer question here.")
    end
    sign_in @admin

    queries = []
    callback = ->(*, payload) { queries << payload[:sql] if payload[:sql].include?("FROM \"users\"") || payload[:sql].include?("FROM \"households\"") }
    ActiveSupport::Notifications.subscribed(callback, "sql.active_record") { get admin_support_requests_path }
    assert_response :success
    assert_operator queries.size, :<=, 4, queries.join("\n")
  end

  test "a request's page shows everything, escaped, with reply and resolve" do
    sign_in @admin
    get admin_support_request_path(@bug)
    assert_response :success

    assert_select "h1", text: "Meals won't drag"
    assert_select "#admin_support_message", text: /Dragging a meal does nothing.*Moving dinner.*It to move/m
    assert_select "#admin_support_details a[href=?]", admin_user_path(users(:one))
    assert_select "#admin_support_details a[href=?]", admin_household_path(households(:one))
    assert_select "#admin_support_details", text: %r{/meals.*The website.*Mozilla/5.0 Test}m
    assert_select "#admin_support_actions a[href^='mailto:alice@example.com?subject=']", text: "Reply by email"
    assert_match "subject=Re%3A%20%5BBug%5D%20Meals%20won%27t%20drag", response.body
    assert_select "#admin_support_actions form[action=?]", admin_support_request_resolution_path(@bug)

    get admin_support_request_path(@idea)
    assert_no_match "<script>x</script>", response.body
    assert_match "&lt;script&gt;x&lt;/script&gt;", response.body
    assert_select "#admin_support_details", text: /Not signed in/
  end

  test "mark resolved records who and when; reopen clears it" do
    sign_in @admin

    post admin_support_request_resolution_path(@bug)
    assert_redirected_to admin_support_request_path(@bug)
    @bug.reload
    assert @bug.resolved?
    assert_equal @admin, @bug.resolved_by

    follow_redirect!
    assert_select "#admin_support_actions", text: /Resolved .* by carol@example.com/m

    delete admin_support_request_resolution_path(@bug)
    assert_redirected_to admin_support_request_path(@bug)
    assert_not @bug.reload.resolved?
    assert_nil @bug.resolved_by
  end

  test "non-admins get the same refusal as other admin pages" do
    # (A 404 doesn't save the session, so sign in again before each request.)
    sign_in users(:one)
    get admin_support_requests_path
    assert_response :not_found

    sign_in users(:one)
    get admin_support_request_path(@bug)
    assert_response :not_found

    sign_in users(:one)
    post admin_support_request_resolution_path(@bug)
    assert_response :not_found
    assert_not @bug.reload.resolved?
  end
end
