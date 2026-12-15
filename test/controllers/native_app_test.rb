require "test_helper"

# What's different for the iOS and Android apps (Ruby Native), which are this
# site in a native shell with "Ruby Native" in the user agent.
class NativeAppTest < ActionDispatch::IntegrationTest
  NATIVE = { "User-Agent" => "Ruby Native iOS" }.freeze

  setup do
    @user = User.create!(email: "native-app-test@example.com", password: "password123")
  end

  test "signing in from the app is always remembered" do
    post user_session_path, params: { user: { email: @user.email, password: "password123", remember_me: "0" } }, headers: NATIVE

    assert_predicate cookies["remember_user_token"], :present?
  end

  test "signing in on the web is remembered only when asked" do
    post user_session_path, params: { user: { email: @user.email, password: "password123", remember_me: "0" } }

    assert_predicate cookies["remember_user_token"], :blank?
  end

  test "every page says who's signed in, signed out included" do
    get new_user_session_path, headers: NATIVE
    assert_select "[data-native-identity='']", 1
    assert_select "[data-native-form]", 1

    post user_session_path, params: { user: { email: @user.email, password: "password123" } }, headers: NATIVE
    get new_support_request_path, headers: NATIVE
    assert_select "[data-native-identity]:not([data-native-identity=''])", 1
    assert_select "[data-native-form]", 1
  end

  test "the store screenshot key signs in the demo household and nothing else does" do
    demo = User.create!(email: MarketingDemo::EMAIL, password: "password123")
    previous, RubyNative.screenshot_key = RubyNative.screenshot_key, "test-key"

    get "/native/screenshots/session", params: { ruby_native_screenshot_key: "wrong", return_to: "/meals" }, headers: NATIVE
    assert_response :unauthorized

    get "/native/screenshots/session", params: { ruby_native_screenshot_key: "test-key", return_to: "/todos" }, headers: NATIVE
    assert_redirected_to "/todos"
    follow_redirect!
    assert_response :success
    assert_equal demo, controller.current_user
  ensure
    RubyNative.screenshot_key = previous
  end
end
