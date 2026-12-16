require "test_helper"

# Menus in the iOS / Android app (Ruby Native): the bar keeps a page's own
# actions apart from the app-wide "More" menu, and list rows open a native
# "•••" menu instead of showing web Edit / Delete buttons. The website keeps
# its own controls.
class NativeMenusTest < ActionDispatch::IntegrationTest
  NATIVE = { "User-Agent" => "Ruby Native iOS" }.freeze

  setup do
    sign_in users(:one) # alice, an admin of household one
    @recipe = Recipe.create!(user: users(:one), title: "Chicken bowls", visibility: "private")
  end

  test "a page's own actions sit in an Actions menu, apart from More" do
    get recipes_path, headers: NATIVE

    assert_select "[data-native-button][data-native-title='Actions'] [data-native-menu-item][data-native-title='Import a recipe']"
    assert_select "[data-native-button][data-native-title='More'] [data-native-menu-item][data-native-title='Import a recipe']", 0
    assert_select "[data-native-button][data-native-title='More'] [data-native-menu-item][data-native-title='Sign Out']"
  end

  test "the tabs all load, and the sections without one are in the More menu" do
    tabs = YAML.load_file(Rails.root.join("config/ruby_native.yml"))["tabs"]
    assert_equal [ "Dashboard", "Meals", "Shopping", "Chores", "To-Dos" ], tabs.pluck("title")

    tabs.each do |tab|
      get tab["path"], headers: NATIVE
      assert_response :success, tab["title"]
    end

    { "Recipes" => recipes_path, "Calendar" => day_calendars_path, "Restock Checklist" => restock_items_path }.each do |title, path|
      assert_select "[data-native-title='More'] [data-native-menu-item][data-native-title=?][data-native-href=?]", title, path
    end
    assert_select "[data-native-title='More'] [data-native-menu-item][data-native-title='Chore Chart']", 0
    assert_select "[data-native-title='More'] [data-native-menu-item][data-native-title='To-Do List']", 0
  end

  test "a page with no actions of its own has only the More menu" do
    get household_path, headers: NATIVE

    assert_select "[data-native-button][data-native-title='More']", 1
    assert_select "[data-native-button][data-native-title='Actions']", 0
  end

  test "a recipe row opens a native menu that drives its hidden web controls" do
    get recipes_path, headers: NATIVE

    anchor = "##{dom_id(@recipe, :native_menu)}"
    assert_select "button#{anchor}", 1
    assert_select "[data-native-menu][data-native-anchor='#{anchor}']", 1 do
      assert_select "[data-native-menu-item][data-native-title='Make a copy'][data-native-click='##{dom_id(@recipe, :copy)}']"
      assert_select "[data-native-menu-item][data-native-title='Edit'][data-native-href='#{edit_recipe_path(@recipe)}']"
      assert_select "[data-native-menu-item][data-native-title='Delete'][data-native-click='##{dom_id(@recipe, :delete)}'][data-native-destructive]"
    end
    assert_select "form.native-hidden button##{dom_id(@recipe, :delete)}", 1
    assert_select "form.native-hidden button##{dom_id(@recipe, :copy)}", 1
  end

  test "the website has no row menus" do
    get recipes_path

    assert_select "[data-native-menu]", 0
    assert_select "##{dom_id(@recipe, :native_menu)}", 0
    assert_select "button##{dom_id(@recipe, :delete)}", 1
  end

  test "ingredient, collection, tag and member rows get menus too" do
    ingredient = Ingredient.where(household: households(:one)).first || skip("no ingredient fixture")
    get ingredients_path, headers: NATIVE
    assert_select "[data-native-menu][data-native-anchor='##{dom_id(ingredient, :native_menu)}'] [data-native-menu-item][data-native-title='Delete'][data-native-click='#ingredient_#{ingredient.id}_delete']"
    assert_select "button#ingredient_#{ingredient.id}_delete", 1

    get household_path, headers: NATIVE
    assert_select "[data-native-menu] [data-native-menu-item][data-native-title='Edit']", minimum: 1
  end

  test "a limited member gets no row menu on recipes" do
    sign_out users(:one)
    limited = HouseholdMember.where(household: households(:one), role: "limited").where.not(user_id: nil).first
    skip("no limited member fixture") unless limited
    sign_in limited.user
    get recipes_path, headers: NATIVE

    assert_select "[data-native-menu]", 0
  end
end
