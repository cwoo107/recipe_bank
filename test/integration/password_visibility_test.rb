require "test_helper"

# Every password input sits in shared/_password_field: a show/hide button
# (password-visibility controller) of its own, with its autocomplete kept.
class PasswordVisibilityTest < ActionDispatch::IntegrationTest
  def assert_password_toggles(autocompletes)
    assert_select "input[type=password]", count: autocompletes.size
    toggles = css_select("[data-controller=password-visibility]")
    assert_equal autocompletes.size, toggles.size

    autocompletes.each do |name, autocomplete|
      toggle = toggles.find { |wrapper| wrapper.at_css("input[name='#{name}']") }
      assert toggle, "no show/hide toggle around #{name}"
      assert_select toggle, "> input[type=password][autocomplete=?][data-password-visibility-target=input]", autocomplete
      assert_select toggle, "> button[type=button][aria-label='Show password'][aria-pressed=false]" \
                            "[data-action='password-visibility#toggle']", count: 1
    end
  end

  test "sign in" do
    get new_user_session_url
    assert_password_toggles("user[password]" => "current-password")
  end

  test "sign up" do
    was_open = Rails.application.config.x.registrations_open
    Rails.application.config.x.registrations_open = true

    get new_user_registration_url
    assert_password_toggles("user[password]" => "new-password", "user[password_confirmation]" => "new-password")
  ensure
    Rails.application.config.x.registrations_open = was_open
  end

  test "account settings" do
    sign_in users(:one)
    get edit_user_registration_url
    assert_password_toggles("user[password]" => "new-password", "user[password_confirmation]" => "new-password",
                            "user[current_password]" => "current-password")
  end

  test "password reset" do
    token = users(:one).send_reset_password_instructions
    get edit_user_password_url(reset_password_token: token)
    assert_password_toggles("user[password]" => "new-password", "user[password_confirmation]" => "new-password")
    assert_select "input[name='user[password]'][autofocus]"
  end

  test "setting a household member's password" do
    sign_in users(:one) # alice, owner of household one
    get edit_household_member_url(household_members(:one)) # bob
    assert_password_toggles("user[password]" => "new-password", "user[password_confirmation]" => "new-password")
  end
end
