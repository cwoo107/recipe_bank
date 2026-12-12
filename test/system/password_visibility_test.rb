require "application_system_test_case"

# The show/hide button inside password fields (password-visibility controller).
class PasswordVisibilityTest < ApplicationSystemTestCase
  test "each field toggles on its own and goes back to hidden on submit" do
    was_open = Rails.application.config.x.registrations_open
    Rails.application.config.x.registrations_open = true
    visit new_user_registration_url

    fill_in "Password", with: "secret-pass-123"
    password = find_field("user[password]")
    confirmation = find_field("user[password_confirmation]")

    within(password.ancestor("[data-controller=password-visibility]")) do
      find("button[aria-label='Show password']").click
      assert_selector "button[aria-pressed=true][aria-label='Hide password']"
    end
    assert_equal "text", password[:type]
    assert_equal "secret-pass-123", password.value
    assert_equal "password", confirmation[:type]

    within(password.ancestor("[data-controller=password-visibility]")) do
      find("button[aria-label='Hide password']").click
      assert_selector "button[aria-pressed=false][aria-label='Show password']"
    end
    assert_equal "password", password[:type]

    within(password.ancestor("[data-controller=password-visibility]")) { find("button[aria-label='Show password']").click }
    assert_equal "text", password[:type]
    # Hidden again by the time a later submit listener runs (Turbo re-adds
    # its own after this one and stops propagation, so it can't be window).
    # The submit is cancelled there, before Turbo sends it, and skips
    # validation of the blank fields.
    page.execute_script(<<~JS)
      document.addEventListener("submit", (event) => {
        window.passwordTypeAtSubmit = event.target.querySelector("[name='user[password]']").type
        event.preventDefault()
      }, { once: true })
      const form = document.querySelector("[name='user[password]']").form
      form.noValidate = true
      form.requestSubmit()
    JS
    assert_equal "password", page.evaluate_script("window.passwordTypeAtSubmit")
    assert_equal "password", password[:type]
  ensure
    Rails.application.config.x.registrations_open = was_open
  end
end
