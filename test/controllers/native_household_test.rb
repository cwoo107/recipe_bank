require "test_helper"

# Household, its members, account settings and Help & Support in the iOS /
# Android app (Ruby Native, Advanced Mode) — see NativeHelper,
# NativeNavigation and native_meals_test — and proof the website doesn't
# change.
class NativeHouseholdTest < ActionDispatch::IntegrationTest
  NATIVE = { "User-Agent" => "Ruby Native iOS" }.freeze

  setup do
    @member = household_members(:one) # Bob, limited, with a login
    sign_in users(:one)               # alice, owner and admin of household :one
  end

  test "the household page: its name as the title, and member links that open native modals" do
    get household_path, headers: NATIVE

    assert_select "[data-native-navbar]", 1
    assert_select "[data-page-title=?]", households(:one).display_name.upcase_first
    assert_select ".native-hidden h1"
    assert_select "turbo-frame#household_members[target='_top']"
    assert_select "a[href=?]", new_household_member_path
    assert_select "a[href=?]", edit_household_member_path(@member)
  end

  test "add and edit member are native modals with Save in the bar" do
    get new_household_member_path, headers: NATIVE
    assert_select "[data-native-form]", 1
    assert_select "[data-page-title='Add member']"
    assert_select "[data-native-submit-button][data-native-title='Save']"
    assert_select "main form .native-hidden [type='submit']"

    get edit_household_member_path(@member), headers: NATIVE
    assert_select "[data-page-title='Edit member']"
    # The page can hold password forms too; Save names the member form.
    assert_select "[data-native-submit-button][data-native-click=?]",
                  "main form[action='#{household_member_path(@member)}'] [type='submit']"
  end

  test "saving or removing a member closes the modal and reloads the household page" do
    patch household_member_path(@member), params: { household_member: { name: "Robert" } }, headers: NATIVE
    assert_redirected_to turbo_refresh_historical_location_url

    delete household_member_path(@member), headers: NATIVE
    assert_redirected_to turbo_refresh_historical_location_url
  end

  test "limited members get no member actions in the app either" do
    sign_in users(:two) # bob, limited
    get household_path, headers: NATIVE

    assert_select "a[href=?]", new_household_member_path, 0
    assert_select "a[href^='/household_members/'][href$='/edit']", 0
  end

  test "Help & Support: a short title and Send in the bar that clicks the support form only" do
    get new_support_request_path, headers: NATIVE

    assert_select "[data-page-title='Help & Support']"
    assert_select "[data-native-submit-button][data-native-title='Send'][data-native-click=?]", "#support_form [type='submit']"
    assert_select "#support_form .native-hidden [type='submit']"
    assert_select "h1.native-hidden"
  end

  test "account settings: a short title, Save names the email/password button, no in-page Back" do
    get edit_user_registration_path, headers: NATIVE

    assert_select "#account_settings_save[type='submit']"
    assert_select "a", text: "← Back", count: 0
  end

  test "saving account settings in the app reloads that screen" do
    user = users(:one)
    user.update!(password: "Long-enough-pass-1", password_confirmation: "Long-enough-pass-1")
    sign_in user
    patch user_registration_path, params: { user: { email: user.email, current_password: "Long-enough-pass-1" } }, headers: NATIVE
    assert_redirected_to turbo_refresh_historical_location_url
  end

  # --- The website is unchanged ---

  test "on the web: the members frame, support page and account settings are as before" do
    get household_path
    assert_select "turbo-frame#household_members:not([target])"
    assert_select "a", text: /Add member/

    get new_support_request_path
    assert_select "title", "Help & support — HomemakersHaven"

    get edit_user_registration_path
    assert_select "a", text: "← Back"
  end

  test "on the web saving a member still redirects to the household page" do
    patch household_member_path(@member), params: { household_member: { name: "Robert" } }
    assert_redirected_to household_path
  end
end
