# The iOS / Android app opens providers' sign-in pages in a separate browser
# sheet, then copies every cookie set by the last response there into the app
# (RubyNative::OAuthMiddleware). That's how signing in works, but when the
# person is already signed in to the app, the sheet's own signed-out session
# would replace theirs.
module NativeSignInSheet
  private

  def keep_session_in_sheet
    request.session_options[:skip] = true if cookies[RubyNative::OAuthMiddleware::COOKIE_NAME].present?
  end
end
