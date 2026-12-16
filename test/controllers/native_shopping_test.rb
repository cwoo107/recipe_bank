require "test_helper"

# The Shopping tab (grocery list), the receipt and restock-match flows off it,
# and the restock checklist in the iOS / Android app (Ruby Native, Advanced
# Mode) — and proof the website doesn't change. Modelled on NativeMealsTest.
class NativeShoppingTest < ActionDispatch::IntegrationTest
  NATIVE = { "User-Agent" => "Ruby Native iOS" }.freeze
  TURBO_ACCEPT = { "Accept" => "text/vnd.turbo-stream.html, text/html, application/xhtml+xml" }.freeze

  setup do
    @user      = users(:one) # alice, an admin
    @household = households(:one)
    @week      = Date.new(2026, 2, 9) # a Monday, like the fixtures' lists
    @line      = grocery_lists(:one)
    @item      = restock_items(:one)
    sign_in @user
  end

  # --- Shopping tab ---

  test "the Shopping tab: one bar titled Shopping, with its actions in the More menu" do
    get grocery_lists_path(date: @week), headers: NATIVE

    assert_select "[data-native-navbar]", 1
    assert_select "[data-page-title='Shopping']"
    assert_select "[data-native-menu-item][data-native-title='Auto generate list'][data-native-click='#auto-generate-list']"
    assert_select "[data-native-menu-item][data-native-title='Upload receipt'][data-native-href=?]", new_receipt_scan_path(date: @week)
    assert_select "[data-native-menu-item][data-native-title='Print shopping list'][data-native-href=?]",
                  week_print_path(format: :pdf, week: @week.iso8601, sections: [ "shopping" ])
    assert_select "[data-native-menu-item][data-native-title='Sign Out']"
    # Auto generate still asks first: the menu clicks the real (hidden) button.
    assert_select ".native-hidden button#auto-generate-list[data-turbo-confirm]"
    assert_select ".native-hidden h1"
  end

  test "Groceries / Restock are bar segments clicking the hidden web tabs" do
    get grocery_lists_path(date: @week, list: "restock"), headers: NATIVE

    assert_select "[data-native-segment]", 2
    assert_select "[data-native-segment][data-native-title='Groceries'][data-native-click='#groceries-tab']:not([data-native-selected])"
    assert_select "[data-native-segment][data-native-title^='Restock ('][data-native-click='#restock-tab'][data-native-selected]"
    assert_select ".native-hidden[role=tablist] button#groceries-tab"
    assert_select ".native-hidden[role=tablist] button#restock-tab"
  end

  test "Add item is a floating button to the form, not the web dialog" do
    get grocery_lists_path(date: @week), headers: NATIVE

    assert_select "[data-native-fab][data-native-href=?]", new_grocery_list_path(week: @week)
    assert_select "turbo-frame#new_grocery_list", 0
  end

  test "week arrows replace the screen with a tick, and filters replace it too" do
    dairy = @household.ingredients.create!(ingredient: "Milk", family: "dairy")
    @household.grocery_lists.create!(ingredient: dairy, week_of: @week, user: @user, units: 1, checked: false)
    get grocery_lists_path(date: @week), headers: NATIVE

    assert_select "a[href='#{grocery_lists_path(date: @week - 1.week)}'][data-turbo-action='replace'][data-native-haptic='selection']"
    assert_select "a[href='#{grocery_lists_path(date: @week + 1.week)}'][data-turbo-action='replace'][data-native-haptic='selection']"
    assert_select "#grocery_family_filters a[data-turbo-action='replace']", minimum: 1
    assert_select "#grocery_list_#{@line.id} button[data-native-haptic='warning']"
  end

  test "limited members get no admin actions on the Shopping tab in the app" do
    sign_in users(:two) # bob, limited
    get grocery_lists_path(date: @week), headers: NATIVE

    assert_select "[data-native-fab]", 0
    assert_select "[data-native-menu-item][data-native-title='Auto generate list']", 0
    assert_select "[data-native-menu-item][data-native-title='Upload receipt']", 0
    assert_select "[data-native-menu-item][data-native-title='Print shopping list']"
  end

  test "the add-item page is a native modal form with Save in the bar" do
    get new_grocery_list_path(week: @week), headers: NATIVE

    assert_select "[data-native-form]", 1
    assert_select "[data-page-title='Add item']"
    assert_select "[data-native-submit-button][data-native-title='Save'][data-native-click=?]", "main form [type='submit']"
    assert_select "[data-native-button][data-native-title='More']", 0
    assert_select "turbo-frame#new_grocery_list[target='_top']"
    assert_select "main form .native-hidden [type='submit']"
    assert_select "a", text: "Back to grocery lists", count: 0
  end

  test "adding from the modal closes it and toasts on the list" do
    assert_difference("GroceryList.count") do
      post create_grocery_list_path, params: { grocery_list: { week_of: @week, entry: "note", note: "Candles" } },
                                     headers: NATIVE.merge(TURBO_ACCEPT)
    end
    assert_redirected_to turbo_refresh_historical_location_url

    get grocery_lists_path(date: @week), headers: NATIVE
    assert_select "[data-native-toast][data-native-toast-message='Added to the list.']", 1
  end

  test "an invalid add re-renders the modal's page, not a stream" do
    post create_grocery_list_path, params: { grocery_list: { week_of: @week, entry: "ingredient", units: 1 } },
                                   headers: NATIVE.merge(TURBO_ACCEPT)
    assert_response :unprocessable_entity
    assert_equal "text/html", response.media_type
  end

  test "ticking a row off still answers in place in the app" do
    patch grocery_list_path(@line), params: { grocery_list: { checked: true } }, headers: NATIVE.merge(TURBO_ACCEPT)
    assert_equal "text/vnd.turbo-stream.html", response.media_type
    assert @line.reload.checked?
  end

  test "saving the edit page in the app closes its modal" do
    patch grocery_list_path(@line), params: { grocery_list: { entry: "ingredient", units: 3 } }, headers: NATIVE.merge(TURBO_ACCEPT)
    assert_redirected_to turbo_refresh_historical_location_url
  end

  test "generating with nothing to confirm reloads the list in place" do
    post generate_grocery_lists_path(date: @week), headers: NATIVE
    assert_redirected_to turbo_refresh_historical_location_url
  end

  # --- Receipts ---

  test "the receipt upload is a native modal through Turbo, with Upload in the bar" do
    get new_receipt_scan_path(date: @week), headers: NATIVE

    assert_select "[data-native-form]", 1
    assert_select "[data-page-title='Upload receipt']"
    assert_select "[data-native-submit-button][data-native-title='Upload'][data-native-click=?]", "main form [type='submit']"
    assert_select "main form[enctype='multipart/form-data']:not([data-turbo])"
    assert_select "main form", 1
    assert_select "a", text: /Back to grocery list/, count: 0
    assert_select "a[href='#{new_receipt_scan_path(date: @week + 7)}'][data-turbo-action='replace']"
  end

  test "a scan waiting on review has Check off in the bar" do
    scan = @household.receipt_scans.create!(user: @user, week_of: @week, status: :awaiting_confirmation, items: [])
    get receipt_scan_path(scan), headers: NATIVE

    assert_select "[data-page-title='Receipt']"
    assert_select "[data-native-submit-button][data-native-title='Check off'][data-native-click='#apply-receipt']"
    assert_select ".native-hidden #apply-receipt"
    assert_select "a", text: /Back to grocery list/, count: 0
  end

  test "a scan still being read keeps the More menu, and its review its own button" do
    scan = @household.receipt_scans.create!(user: @user, week_of: @week, status: :pending)
    get receipt_scan_path(scan), headers: NATIVE

    assert_select "[data-native-submit-button]", 0
    assert_select "[data-native-button][data-native-title='More']"
  end

  test "checking off a receipt in the app goes back to the list" do
    scan = @household.receipt_scans.create!(user: @user, week_of: @week, status: :awaiting_confirmation, items: [])
    post apply_receipt_scan_path(scan), headers: NATIVE
    assert_redirected_to turbo_recede_historical_location_url
  end

  # --- Restock matches ---

  test "confirming restock matches is a modal that closes onto the list" do
    oil = @household.ingredients.create!(ingredient: "Extra virgin olive oil", family: "pantry")
    @household.grocery_lists.create!(ingredient: oil, week_of: @week, user: @user, units: 1, checked: false)
    @household.restock_items.create!(name: "Olive oil", restock_category: restock_categories(:kitchen_one), user: @user, restock: true)

    get new_restock_match_path(date: @week), headers: NATIVE
    assert_select "[data-page-title='Restock matches']"
    assert_select "[data-native-submit-button][data-native-title='Save']"
    assert_select "main form .native-hidden [type='submit']"
    assert_select "a", text: /Back to grocery list/, count: 0

    post restock_matches_path(date: @week), headers: NATIVE
    assert_redirected_to turbo_refresh_historical_location_url
  end

  # --- Restock checklist ---

  test "the restock checklist: title, More menu items, FAB, and no web dialogs" do
    get restock_items_path, headers: NATIVE

    assert_select "[data-page-title='Restock']"
    assert_select ".native-hidden h1"
    assert_select "[data-native-fab][data-native-href=?]", new_restock_item_path
    assert_select "[data-native-menu-item][data-native-title='Stores'][data-native-href=?]", stores_path
    assert_select "[data-native-menu-item][data-native-title='Linked ingredients'][data-native-href=?]", restock_matches_path
    assert_select "[data-native-menu-item][data-native-title='Add a list'][data-native-href=?]", new_restock_category_path
    assert_select "main dialog", 0
    assert_select "turbo-frame[src]", 0
    # Cards open their edit modal; lists link to rename and quick add.
    assert_select "#restock_item_#{@item.id} a[data-tap-edit-target='edit'][href=?]", edit_restock_item_path(@item)
    assert_select "a[href=?]", edit_restock_category_path(restock_categories(:bathrooms_one))
    assert_select "a[href=?]", new_restock_item_path(restock_category_id: restock_categories(:bathrooms_one).id)
    assert_select "#restock_item_#{@item.id} button[data-native-haptic='selection']", 2
  end

  test "limited members get no admin actions on the restock checklist in the app" do
    sign_in users(:two)
    get restock_items_path, headers: NATIVE

    assert_select "[data-native-fab]", 0
    assert_select "[data-native-menu-item][data-native-title='Stores']", 0
    assert_select "a[data-tap-edit-target]", 0
  end

  test "restock item and list forms are native modals with Save in the bar" do
    get new_restock_item_path(restock_category_id: restock_categories(:kitchen_one).id), headers: NATIVE
    assert_select "[data-page-title='Add item']"
    assert_select "[data-native-submit-button][data-native-click='#submit_restock_item']"
    assert_select "turbo-frame#new_restock_item[target='_top']"
    assert_select "main form", 1

    get edit_restock_item_path(@item), headers: NATIVE
    assert_select "[data-page-title='Edit item']"
    assert_select "[data-native-submit-button][data-native-click='#submit_restock_item_#{@item.id}']"
    assert_select ".native-hidden #submit_restock_item_#{@item.id}"
    assert_select "form[action='#{restock_item_path(@item)}'] button[data-native-haptic='warning']", text: "Delete item"
    assert_select "form[action='#{mark_stocked_restock_item_path(@item)}'] input[name=context][value=modal]"

    get edit_restock_category_path(restock_categories(:kitchen_one)), headers: NATIVE
    assert_select "[data-page-title='Rename list']"
    assert_select "[data-native-submit-button][data-native-click=?]", "main form [type='submit']"
  end

  test "restock forms close their modal in the app" do
    post restock_items_path, params: { restock_item: { name: "Soap", restock_category_id: restock_categories(:kitchen_one).id } },
                             headers: NATIVE.merge(TURBO_ACCEPT)
    assert_redirected_to turbo_refresh_historical_location_url

    patch restock_item_path(@item), params: { restock_item: { name: "Tissues" } }, headers: NATIVE.merge(TURBO_ACCEPT)
    assert_redirected_to turbo_refresh_historical_location_url

    patch mark_stocked_restock_item_path(@item), params: { context: "modal" }, headers: NATIVE.merge(TURBO_ACCEPT)
    assert_redirected_to turbo_refresh_historical_location_url

    patch restock_category_path(restock_categories(:kitchen_one)), params: { restock_category: { name: "Cupboard" } },
                                                                    headers: NATIVE.merge(TURBO_ACCEPT)
    assert_redirected_to turbo_refresh_historical_location_url

    delete restock_item_path(@item), headers: NATIVE.merge(TURBO_ACCEPT)
    assert_redirected_to turbo_refresh_historical_location_url
  end

  test "checking in from a card still answers in place in the app" do
    patch mark_restock_restock_item_path(@item), headers: NATIVE.merge(TURBO_ACCEPT)
    assert_equal "text/vnd.turbo-stream.html", response.media_type
  end

  test "the stores page has a title of its own in the app" do
    get stores_path, headers: NATIVE
    assert_select "[data-page-title='Stores']"
  end

  # --- The website is unchanged ---

  test "on the web the Shopping tab keeps its heading, buttons, tabs and dialog" do
    get grocery_lists_path(date: @week)

    assert_select "[data-native-fab]", 0
    assert_select "turbo-frame#new_grocery_list[src]"
    assert_select "button[data-action='dialog#open']", text: /Add an ingredient/
    assert_select "button#groceries-tab[data-action='tabs#show']"
    assert_select "a[data-turbo-action]", 0
    assert_select "a[href=?]", new_receipt_scan_path(date: @week), text: /Upload Receipt/
    assert_select "title", "Grocery lists"
  end

  test "on the web adding still answers the dialog with a stream, and the upload form skips Turbo" do
    post create_grocery_list_path, params: { grocery_list: { week_of: @week, entry: "note", note: "Candles" } },
                                   headers: { "Accept" => "text/vnd.turbo-stream.html, text/html" }
    assert_equal "text/vnd.turbo-stream.html", response.media_type

    get new_grocery_list_path(week: @week)
    assert_select "turbo-frame#new_grocery_list:not([target])"

    get new_receipt_scan_path(date: @week)
    assert_select "form[data-turbo='false']"
    assert_select "a", text: /Back to grocery list/
  end

  test "on the web the restock checklist keeps its dialogs and streams" do
    get restock_items_path
    assert_select "turbo-frame#new_restock_item[src]"
    assert_select "turbo-frame#stores[src]"
    assert_select "a[data-tap-edit-target]", 0

    post restock_items_path, params: { restock_item: { name: "Soap", restock_category_id: restock_categories(:kitchen_one).id } },
                             headers: { "Accept" => "text/vnd.turbo-stream.html, text/html" }
    assert_equal "text/vnd.turbo-stream.html", response.media_type

    get edit_restock_item_path(@item)
    assert_select "button", text: "Delete item", count: 0
    assert_select "input[name=context]", 0
  end

  test "on the web finishing a flow redirects as before" do
    post generate_grocery_lists_path(date: @week)
    assert_redirected_to grocery_lists_url(date: @week)

    scan = @household.receipt_scans.create!(user: @user, week_of: @week, status: :awaiting_confirmation, items: [])
    post apply_receipt_scan_path(scan)
    assert_redirected_to grocery_lists_url(date: @week)
  end
end
