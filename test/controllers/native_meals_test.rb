require "test_helper"

# The Meals screen in the iOS / Android app (Ruby Native, Advanced Mode) —
# the reference for how every screen gets native chrome (see NativeHelper and
# NativeNavigation) — and proof the website doesn't change.
class NativeMealsTest < ActionDispatch::IntegrationTest
  NATIVE = { "User-Agent" => "Ruby Native iOS" }.freeze

  setup do
    @meal = meals(:one) # household :one
    sign_in users(:one) # alice, an admin
  end

  test "one native bar per page, with the page's title, actions and the More menu" do
    get meals_path, headers: NATIVE

    assert_select "[data-native-navbar]", 1
    assert_select "[data-page-title='Meals']"
    assert_select "[data-native-button][data-native-title='Actions'] [data-native-menu-item][data-native-title='Week stats'][data-native-click='#week-stats-toggle']"
    assert_select "[data-native-menu-item][data-native-title='Print meal plan']"
    assert_select "[data-native-menu-item][data-native-title='Recurring meals'][data-native-href='#{recurring_meals_path}']"
    assert_select "[data-native-menu-item][data-native-title='Compact cards'][data-native-click='#compact-meals-toggle']"
    assert_select "[data-native-menu-item][data-native-title='Sign Out']"
    # The controls those items click stay on the page.
    assert_select "#week-stats-toggle"
    assert_select "#compact-meals-toggle"
  end

  test "Add meal is a floating button to the form, not the web dialog" do
    week = @meal.date.beginning_of_week
    get meals_path(date: week), headers: NATIVE

    assert_select "[data-native-fab]", 1
    assert_select "[data-native-fab][data-native-href=?]", new_meal_path(week:)
    assert_select "turbo-frame#new_meal", 0
    assert_select "a[href^='#{new_meal_path}?date='][data-native-haptic='selection']"
    assert_select "a[href='#{edit_meal_path(@meal)}']", minimum: 1
  end

  test "the big web heading is hidden and week arrows replace the screen" do
    get meals_path, headers: NATIVE

    assert_select ".native-hidden h1"
    assert_select "a[data-turbo-action='replace'][data-native-haptic='selection']", 2
    assert_select "meta[name=viewport][content$=',maximum-scale=1']"
  end

  test "limited members get no admin actions in the app either" do
    sign_in users(:two) # bob, limited
    get meals_path, headers: NATIVE

    assert_select "[data-native-fab]", 0
    assert_select "[data-native-menu-item][data-native-title='Recurring meals']", 0
    assert_select "[data-native-menu-item][data-native-title='Print meal plan']"
    assert_select "a[href^='#{new_meal_path}']", 0
  end

  test "the new-meal page is a native modal form with Save in the bar and no More menu" do
    get new_meal_path, headers: NATIVE

    assert_select "[data-native-form]", 1
    assert_select "[data-page-title='Add meal']"
    assert_select "[data-native-submit-button][data-native-title='Save'][data-native-click=?]", "main form [type='submit']"
    assert_select "[data-native-button][data-native-title='More']", 0
    assert_select "turbo-frame#new_meal[target='_top']"
    assert_select "main form .native-hidden [type='submit']"
    assert_select "a", text: "Back to meals", count: 0
  end

  test "saving from the modal closes it and toasts on the screen underneath" do
    assert_difference("Meal.count") do
      post meals_path, params: { meal: { date: @meal.date, meal_name: @meal.meal_name, recipe_id: @meal.recipe_id } },
                       headers: NATIVE.merge("Accept" => "text/vnd.turbo-stream.html, text/html, application/xhtml+xml")
    end
    assert_redirected_to turbo_refresh_historical_location_url

    follow_redirect!(headers: NATIVE.dup)
    get meals_path, headers: NATIVE
    assert_select "[data-native-toast][data-native-toast-message='Meal was successfully added.']", 1
  end

  test "editing from the modal closes it too" do
    patch meal_path(@meal), params: { meal: { servings: 3 } },
                            headers: NATIVE.merge("Accept" => "text/vnd.turbo-stream.html, text/html, application/xhtml+xml")
    assert_redirected_to turbo_refresh_historical_location_url
  end

  test "removing a meal from the board reloads the board" do
    delete meal_path(@meal), headers: NATIVE.merge("Referer" => meals_url)
    assert_redirected_to turbo_refresh_historical_location_url
  end

  test "removing a meal from its own page goes back" do
    delete meal_path(@meal), headers: NATIVE.merge("Referer" => meal_url(@meal))
    assert_redirected_to turbo_recede_historical_location_url
  end

  test "alerts stay web banners in the app" do
    sign_in users(:two) # limited: creating is denied with an alert
    post meals_path, params: { meal: { meal_name: "Dinner" } }, headers: NATIVE.merge("Referer" => meals_url)
    follow_redirect!(headers: NATIVE.dup)

    assert_select "[data-native-toast]", 0
    assert_select "[data-controller=flash]", text: /Only household admins/
  end

  # --- The website is unchanged ---

  test "on the web: no native-only markup that matters, and the dialogs still work" do
    get meals_path

    assert_select "[data-native-fab]", 0
    assert_select "turbo-frame#new_meal[src]"
    assert_select "button[data-action='dialog#open']", minimum: 1
    assert_select "a[data-turbo-action]", 0
    assert_select "meta[name=viewport][content='width=device-width,initial-scale=1,viewport-fit=cover']"
    assert_select "title", "Meals"
  end

  test "on the web the form keeps its frame and creating still answers the dialog with a stream" do
    get new_meal_path
    assert_select "turbo-frame#new_meal:not([target])"

    post meals_path, params: { meal: { date: @meal.date, meal_name: @meal.meal_name, recipe_id: @meal.recipe_id } },
                     headers: { "Accept" => "text/vnd.turbo-stream.html, text/html" }
    assert_equal "text/vnd.turbo-stream.html", response.media_type
  end

  test "on the web a notice is the web flash, not a toast" do
    post meals_path, params: { meal: { date: @meal.date, meal_name: @meal.meal_name, recipe_id: @meal.recipe_id } }
    assert_redirected_to meals_url
    follow_redirect!

    assert_select "[data-native-toast]", 0
    assert_select "[data-controller=flash]", text: /Meal was successfully added/
  end
end
