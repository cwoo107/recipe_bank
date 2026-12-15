# The native app has no browser session to keep: without a remember-me cookie,
# people are signed out whenever iOS or Android closes it. So every sign-in
# from the app (the form, sign-up, a password reset) is remembered, whether or
# not "Remember me" was ticked. Prepended so it runs before Devise's own
# rememberable hook, which is what sets the cookie.
#
# The cookie is built from the password's salt, and Devise raises without one,
# so an account with no password is signed in without being remembered.
Warden::Manager.prepend_after_set_user(except: :fetch) do |record, warden, _options|
  next unless warden.request.user_agent.to_s.include?("Ruby Native")
  next unless record.respond_to?(:remember_me=) && record.authenticatable_salt.present?

  record.remember_me = true
end
