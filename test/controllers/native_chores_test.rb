require "test_helper"

# The Chore Chart and its forms in the iOS / Android app (Ruby Native,
# Advanced Mode) — see NativeHelper, NativeNavigation and native_meals_test —
# and proof the website doesn't change.
class NativeChoresTest < ActionDispatch::IntegrationTest
  NATIVE = { "User-Agent" => "Ruby Native iOS" }.freeze
  STREAM_OR_HTML = "text/vnd.turbo-stream.html, text/html, application/xhtml+xml".freeze

  setup do
    @chore = chores(:one)              # household :one, weekly, so it's on this week's board
    @category = chore_categories(:chores_one)
    sign_in users(:one)                # alice, an admin
  end

  test "the chart's bar: title, Week / Table segments, More menu items and the New chore button" do
    get weekly_chores_path, headers: NATIVE

    assert_select "[data-native-navbar]", 1
    assert_select "[data-page-title='Chores']"
    assert_select "[data-native-segment]", 2
    assert_select "[data-native-segment][data-native-title='Week'][data-native-selected]"
    assert_select "[data-native-segment][data-native-title='Table'][data-native-href=?]", weekly_chores_path(view: "table")
    assert_select "[data-native-menu-item][data-native-title='Templates'][data-native-href=?]", chore_templates_path
    assert_select "[data-native-menu-item][data-native-title='Print chore chart']"
    assert_select "[data-native-menu-item][data-native-title='Export CSV'][data-native-href=?]", chore_export_path(format: :csv)
    assert_select "[data-native-menu-item][data-native-title='Export Excel'][data-native-href=?]", chore_export_path(format: :xlsx)
    assert_select "[data-native-menu-item][data-native-title='Import chores'][data-native-href=?]", new_chore_import_path
    assert_select "[data-native-fab]", 1
    assert_select "[data-native-fab][data-native-href^=?]", new_chore_path
  end

  test "the web heading and view switch are hidden, and the week arrows replace the screen" do
    get weekly_chores_path, headers: NATIVE

    assert_select ".native-hidden h1"
    assert_select "nav.native-hidden[aria-label='Chore Chart view']"
    assert_select "a[data-turbo-action='replace'][data-native-haptic='selection']", 2
  end

  test "the Table segment is selected on the Table View" do
    get weekly_chores_path(view: "table"), headers: NATIVE

    assert_select "[data-native-segment][data-native-title='Table'][data-native-selected]"
    assert_select "[data-native-segment][data-native-title='Week']:not([data-native-selected])"
  end

  test "tapping a card opens the chore's edit page, and category tiles open their pages, not web dialogs" do
    get weekly_chores_path, headers: NATIVE

    assert_select "a[data-tap-edit-target='edit'][href^=?]", edit_chore_path(@chore), minimum: 1
    assert_select "turbo-frame[id^='edit_chore_']", 0
    assert_select "a[href^=?]", edit_chore_category_path(@category), minimum: 1
    assert_select "a[href^=?]", new_chore_category_path, minimum: 1
    assert_select "turbo-frame[id^='new_chore_category']", 0
  end

  test "Edit on the Table View opens the chore's edit page, not a web dialog" do
    get weekly_chores_path(view: "table"), headers: NATIVE

    assert_select "#chore_mobile_#{@chore.id} a[href=?]", edit_chore_path(@chore), text: "Edit"
    assert_select "#chore_mobile_#{@chore.id} dialog", 0
    assert_select "#chore_mobile_#{@chore.id}[data-controller='dialog']", 0
  end

  test "the edit page has the day and tasks the Table View's web dialog has" do
    get edit_chore_path(@chore), headers: NATIVE

    assert_select "select[name='chore[default_weekday]']", 1
    assert_select "#chore_tasks_mobile_#{@chore.id} form[action=?]", chore_chore_tasks_path(@chore)

    patch chore_path(@chore), params: { chore: { name: @chore.name, default_weekday: "3" } }, headers: NATIVE
    assert_equal 3, @chore.reload.default_weekday
  end

  test "limited members get no admin actions in the app either" do
    sign_in users(:two) # bob, limited
    get weekly_chores_path, headers: NATIVE

    assert_select "[data-native-fab]", 0
    assert_select "[data-native-menu-item][data-native-title='Import chores']", 0
    assert_select "[data-native-menu-item][data-native-title='Print chore chart']"
    assert_select "[data-native-menu-item][data-native-title='Templates']"
    assert_select "a[href^=?]", edit_chore_path(@chore), 0
    assert_select "a[href^=?]", new_chore_category_path, 0
  end

  test "new and edit chore are native modal forms with Save in the bar" do
    get new_chore_path, headers: NATIVE
    assert_select "[data-native-form]", 1
    assert_select "[data-page-title='New chore']"
    assert_select "[data-native-submit-button][data-native-title='Save']"
    assert_select "[data-native-button][data-native-title='More']", 0
    assert_select "main form .native-hidden [type='submit']"

    get edit_chore_path(@chore), headers: NATIVE
    assert_select "[data-page-title='Edit chore']"
    # Delete is a second form on the page, so Save names the chore form.
    assert_select "[data-native-submit-button][data-native-click=?]", "main form:not(.button_to) [type='submit']"
    assert_select "form.button_to[action=?] [data-native-haptic='warning']", chore_path(@chore)
    assert_select "turbo-frame#edit_chore_#{@chore.id}[target='_top']"
  end

  test "saving or deleting a chore from the modal closes it and reloads the chart" do
    assert_difference("Chore.count") do
      post chores_path, params: { chore: { name: "Water plants", frequency: "weekly" }, return_to: weekly_chores_path },
                        headers: NATIVE
    end
    assert_redirected_to turbo_refresh_historical_location_url

    patch chore_path(@chore), params: { chore: { name: "Trash night" } }, headers: NATIVE
    assert_redirected_to turbo_refresh_historical_location_url

    assert_difference("Chore.count", -1) do
      delete chore_path(@chore), headers: NATIVE
    end
    assert_redirected_to turbo_refresh_historical_location_url

    get weekly_chores_path, headers: NATIVE
    assert_select "[data-native-toast][data-native-toast-message='Chore was successfully deleted.']", 1
  end

  test "chore category pages are native modals; a rejected name stays on the form" do
    get new_chore_category_path(return_to: weekly_chores_path), headers: NATIVE
    assert_select "[data-page-title='New category']"
    assert_select "turbo-frame[target='_top']"
    assert_select "input[type=hidden][name=modal]"

    get edit_chore_category_path(@category), headers: NATIVE
    assert_select "[data-page-title='Edit category']"
    assert_select "[data-native-submit-button][data-native-click=?]", "main form:not(.button_to) [type='submit']"

    post chore_categories_path, params: { chore_category: { name: "Yard" }, return_to: weekly_chores_path, modal: 1 }, headers: NATIVE
    assert_redirected_to turbo_refresh_historical_location_url

    patch chore_category_path(@category), params: { chore_category: { name: "" }, modal: 1 }, headers: NATIVE
    assert_response :unprocessable_entity
    assert_select "[data-page-title='Edit category']"
  end

  test "the import steps: titles, no in-page back links, and Turbo (not a full-page post) in the app" do
    get new_chore_import_path, headers: NATIVE
    assert_select "[data-page-title='Import chores']"
    assert_select "a", text: /Back to Chore Chart/, count: 0
    assert_select "form[data-turbo='false']", 0
    assert_select "form[enctype='multipart/form-data']"
  end

  test "templates: a short title and the web header hidden" do
    get chore_templates_path, headers: NATIVE
    assert_select "[data-page-title='Templates']"
    assert_select ".native-hidden h1"
  end

  # --- The website is unchanged ---

  test "on the web: the dialogs, the view switch and the full-page upload are as before" do
    get weekly_chores_path

    assert_select "[data-native-fab]", 0
    assert_select "a[data-turbo-action]", 0
    assert_select "button[data-tap-edit-target='edit']", minimum: 1
    assert_select "turbo-frame[id^='edit_chore_'][src]", minimum: 1
    assert_select "turbo-frame[id^='new_chore_category'][src]", minimum: 1
    assert_select "title", "Chore Chart"

    get new_chore_import_path
    assert_select "form[data-turbo='false']", 2
    assert_select "a", text: /Back to Chore Chart/

    get edit_chore_category_path(@category)
    assert_select "input[name=modal]", 0
  end

  test "on the web the Table View still edits in a dialog, and the edit page has no day or tasks" do
    get weekly_chores_path(view: "table")
    assert_select "#chore_mobile_#{@chore.id}[data-controller='dialog'][data-dialog-open-value='false'][data-action='click->dialog#backdropClose']"
    assert_select "#chore_mobile_#{@chore.id} button[data-action='dialog#open']", text: "Edit"
    assert_select "#chore_mobile_#{@chore.id} dialog form[action=?]", chore_path(@chore)

    get edit_chore_path(@chore)
    assert_select "select[name='chore[default_weekday]']", 0
    assert_select "#chore_tasks_mobile_#{@chore.id}", 0
  end

  test "on the web saving still lands on return_to with a flash" do
    patch chore_path(@chore), params: { chore: { name: "Trash night" }, return_to: weekly_chores_path(date: "2026-01-05") }
    assert_redirected_to weekly_chores_path(date: "2026-01-05")

    post chore_categories_path, params: { chore_category: { name: "" }, return_to: weekly_chores_path }
    assert_redirected_to weekly_chores_path
    assert_equal "Name can't be blank", flash[:alert]
  end
end
