# App store screenshots: rubynative.com opens the live site in the native app
# with this key and is signed in as the made-up demo household (MarketingDemo),
# never a real one. Without the key set, the sign-in endpoint is a 404.
RubyNative.configure do |config|
  config.screenshot_key = ENV["RUBY_NATIVE_SCREENSHOT_KEY"].presence
  config.screenshot_sign_in = ->(helper) do
    demo = User.find_by!(email: MarketingDemo::EMAIL)
    helper.request.env["warden"].set_user(demo, scope: :user)
  end
end
