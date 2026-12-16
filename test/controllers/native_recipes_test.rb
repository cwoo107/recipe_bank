require "test_helper"

# The Recipes tab in the iOS / Android app (Ruby Native, Advanced Mode):
# recipes, collections, ingredients, tags, steps, nutrition facts and recipe
# imports get native chrome (see NativeHelper and NativeNavigation, and
# native_meals_test.rb for the reference screen) — and the website doesn't
# change.
class NativeRecipesTest < ActionDispatch::IntegrationTest
  NATIVE = { "User-Agent" => "Ruby Native iOS" }.freeze
  STREAM = "text/vnd.turbo-stream.html, text/html, application/xhtml+xml".freeze

  setup do
    sign_in users(:one) # alice, an admin of household one
    @recipe = Recipe.create!(user: users(:one), title: "Chicken bowls", visibility: "private")
  end

  # --- Recipes list ---

  test "the recipes list has a title, a segment switcher, New recipe and Import" do
    get recipes_path, headers: NATIVE

    assert_select "[data-native-navbar]", 1
    assert_select "[data-page-title='Recipes']"
    assert_select "[data-native-segment][data-native-title='Recipes'][data-native-href='#{recipes_path}'][data-native-selected]"
    assert_select "[data-native-segment][data-native-title='Collections'][data-native-href='#{collections_path}']"
    assert_select "[data-native-segment][data-native-title='Ingredients'][data-native-href='#{ingredients_path}']"
    assert_select "[data-native-menu-item][data-native-title='Import a recipe'][data-native-href='#{new_recipe_import_path}']"
    assert_select "[data-native-menu-item][data-native-title='Recipe tags'][data-native-href='#{tags_path}']"
    assert_select "[data-native-fab][data-native-href='#{new_recipe_path}']"
    # The web heading and tab row are hidden, and the other lists aren't loaded.
    assert_select ".native-hidden h1", minimum: 2
    assert_select "turbo-frame#collections-index", 0
    assert_select "turbo-frame#ingredients-index", 0
  end

  test "switching between our and public recipes replaces the screen" do
    get recipes_path, headers: NATIVE

    assert_select "a[href='#{recipes_path(scope: 'public')}'][data-turbo-action='replace'][data-native-haptic='selection']"
    assert_select "a[href='#{recipes_path(scope: 'household')}'][data-turbo-action='replace']"
  end

  test "limited members get no New recipe or Import in the app either" do
    sign_in users(:two) # bob, limited
    get recipes_path, headers: NATIVE

    assert_select "[data-native-fab]", 0
    assert_select "[data-native-menu-item][data-native-title='Import a recipe']", 0
    assert_select "[data-native-segment]", 3
  end

  # --- A recipe ---

  test "a recipe's own controls are in the bar and click the hidden web ones" do
    get recipe_path(@recipe), headers: NATIVE

    assert_select "[data-page-title='Chicken bowls']"
    assert_select "[data-native-button][data-native-title='Actions'] [data-native-menu-item][data-native-title='Edit recipe'][data-native-click='#recipe-edit-toggle']"
    assert_select "button[data-action='edit-mode#toggle']", text: "Done editing", count: 1
    assert_select "[data-native-menu-item][data-native-title='Print recipe'][data-native-href='#{recipe_print_path(@recipe, format: :pdf)}']"
    assert_select "[data-native-menu-item][data-native-title='Make a copy'][data-native-click='#duplicate-recipe']"
    assert_select "[data-native-menu-item][data-native-title='Make public'][data-native-click='#visibility_button_#{@recipe.id} button']"
    assert_select "[data-native-menu-item][data-native-title='Delete recipe'][data-native-click='#delete-recipe'][data-native-destructive]"

    # What they click is still on the page (hidden in the app), and edit mode
    # still works off the same toggle.
    assert_select "#favorite_button_#{@recipe.id}", 1
    assert_select "#recipe-edit-toggle[data-action='click->edit-mode#toggle']"
    assert_select "button#duplicate-recipe"
    assert_select "button#delete-recipe[data-native-haptic='warning']"
    assert_select "#visibility_button_#{@recipe.id} button"
    assert_select "#recipe_heading .native-hidden #recipe_title"
    assert_select "#recipe_heading form[action='#{recipe_path(@recipe, format: :turbo_stream)}']"
    assert_select "a", text: /Back to recipes/, count: 0
  end

  test "the website's star sits beside the recipe's name: grey, then gold once favourited" do
    star = "button#favorite_button_#{@recipe.id}"

    get recipe_path(@recipe), headers: NATIVE
    assert_select "div:has(> h1[data-page-title]) #{star}.text-gray-300", 1
    assert_select "[data-native-click='#favorite_button_#{@recipe.id}']", 0

    users(:one).user_favorites.create!(recipe: @recipe)
    get recipe_path(@recipe), headers: NATIVE
    assert_select "div:has(> h1[data-page-title]) #{star}.text-yellow-500", 1
  end

  test "the website has no Done editing button of the app's" do
    get recipe_path(@recipe)
    assert_select "button", text: "Done editing", count: 0
  end

  test "limited members can favourite and print a recipe, nothing else" do
    sign_in users(:two) # bob, limited
    get recipe_path(@recipe), headers: NATIVE

    assert_select "#favorite_button_#{@recipe.id}", 1
    assert_select "[data-native-menu-item][data-native-title='Print recipe']"
    assert_select "[data-native-click='#recipe-edit-toggle']", 0
    assert_select "[data-native-menu-item][data-native-title='Make a copy']", 0
    assert_select "[data-native-menu-item][data-native-title='Delete recipe']", 0
    assert_select "[data-native-menu-item][data-native-title^='Make p']", 0
  end

  test "someone else's public recipe offers Save to Our Recipes" do
    public_recipe = Recipe.create!(user: users(:three), title: "Carol's stew", visibility: "public")
    get recipe_path(public_recipe), headers: NATIVE

    assert_select "[data-native-menu-item][data-native-title='Save to Our Recipes'][data-native-click='#save-recipe-to-household']"
    assert_select "button#save-recipe-to-household"
    assert_select "[data-native-click='#recipe-edit-toggle']", 0
  end

  test "favouriting in the app swaps the star in place, like the website" do
    patch toggle_favorite_recipe_path(@recipe), headers: NATIVE.merge("Accept" => STREAM)

    assert_response :success
    assert_select "turbo-stream[action='replace'][target='favorite_button_#{@recipe.id}']"
    assert_includes response.body, "text-yellow-500"
    assert users(:one).favorited?(@recipe)
  end

  test "making a recipe public in the app reloads it too" do
    patch toggle_visibility_recipe_path(@recipe), headers: NATIVE.merge("Accept" => STREAM)

    assert_redirected_to recipe_url(@recipe)
    assert @recipe.reload.public?
  end

  test "deleting a recipe from its own screen goes back; from the list it reloads the list" do
    delete recipe_path(@recipe), headers: NATIVE.merge("Referer" => recipe_url(@recipe))
    assert_redirected_to turbo_recede_historical_location_url

    other = Recipe.create!(user: users(:one), title: "Soup")
    delete recipe_path(other), headers: NATIVE.merge("Referer" => recipes_url)
    assert_redirected_to turbo_refresh_historical_location_url
  end

  test "the new-recipe page is a native modal form with Save in the bar" do
    get new_recipe_path, headers: NATIVE

    assert_select "[data-native-form]", 1
    assert_select "[data-page-title='New recipe']"
    assert_select "[data-native-submit-button][data-native-title='Save'][data-native-click=?]", "main form [type='submit']"
    assert_select "[data-native-button][data-native-title='More']", 0
    assert_select "main form .native-hidden [type='submit']"
    assert_select "a", text: /Back to recipes/, count: 0
  end

  test "editing a recipe from the modal closes it" do
    get edit_recipe_path(@recipe), headers: NATIVE
    assert_select "[data-page-title='Edit recipe']"
    assert_select "[data-native-submit-button]"

    patch recipe_path(@recipe), params: { recipe: { title: "Beef bowls" } }, headers: NATIVE.merge("Accept" => STREAM)
    assert_redirected_to turbo_refresh_historical_location_url
  end

  test "the recipe page's inline title field still saves in place in the app" do
    patch recipe_path(@recipe, format: :turbo_stream), params: { recipe: { title: "Beef bowls" } }, headers: NATIVE

    assert_equal "text/vnd.turbo-stream.html", response.media_type
    assert_equal "Beef bowls", @recipe.reload.title
  end

  # --- Collections and ingredients (the other two segments) ---

  test "collections are a segment of their own, with New collection and pushed screens" do
    collection = collections(:one) # alice's
    get collections_path, headers: NATIVE

    assert_select "[data-page-title='Collections']"
    assert_select "[data-native-segment][data-native-title='Collections'][data-native-selected]"
    assert_select "[data-native-fab][data-native-href='#{new_collection_path}']"
    assert_select "a[href='#{collection_path(collection)}'][data-turbo-frame='_top']"
    assert_select "a[href='#{edit_collection_path(collection)}'][data-turbo-frame='_top']"
    assert_select "a[data-turbo='false']", 0
  end

  test "a collection's screen has Edit and Delete in the bar; deleting it goes back" do
    collection = collections(:one)
    get collection_path(collection), headers: NATIVE

    assert_select "[data-page-title='#{collection.title}']"
    assert_select "[data-native-button][data-native-title='Actions'] [data-native-menu-item][data-native-title='Edit collection'][data-native-href='#{edit_collection_path(collection)}']"
    assert_select "[data-native-menu-item][data-native-click='#delete-collection']"
    assert_select "button#delete-collection[data-turbo-frame='_top']"
    assert_select "button", text: /Back to collections/, count: 0

    delete collection_path(collection), headers: NATIVE.merge("Accept" => STREAM, "Referer" => collection_url(collection))
    assert_redirected_to turbo_recede_historical_location_url
  end

  test "deleting a collection from the list still updates the list in place" do
    delete collection_path(collections(:one)), headers: NATIVE.merge("Accept" => STREAM, "Referer" => collections_url)
    assert_equal "text/vnd.turbo-stream.html", response.media_type
  end

  test "editing a collection is a native modal that closes on save" do
    collection = collections(:one)
    get edit_collection_path(collection), headers: NATIVE
    assert_select "[data-page-title='Edit collection']"
    assert_select "turbo-frame#collection[target='_top']"
    assert_select "main form .native-hidden [type='submit']"

    patch collection_path(collection), params: { collection: { title: "Weeknights" } }, headers: NATIVE
    assert_redirected_to turbo_refresh_historical_location_url
  end

  test "someone else's collection gets no Edit or Delete" do
    collections(:one).update!(public: true)
    sign_in users(:two) # bob, who doesn't own collection :one
    get collection_path(collections(:one)), headers: NATIVE

    assert_select "[data-page-title='#{collections(:one).title}']"
    assert_select "[data-native-href='#{edit_collection_path(collections(:one))}']", 0
    assert_select "[data-native-menu-item][data-native-click='#delete-collection']", 0
  end

  test "ingredients are a segment of their own, with pushed screens and modal forms" do
    ingredient = ingredients(:one)
    get ingredients_path, headers: NATIVE

    assert_select "[data-page-title='Ingredients']"
    assert_select "[data-native-segment][data-native-title='Ingredients'][data-native-selected]"
    assert_select "[data-native-fab][data-native-href='#{new_ingredient_path}']"
    assert_select "a[href='#{ingredient_path(ingredient)}'][data-turbo-frame='_top']", minimum: 1
    assert_select "a[href='#{edit_ingredient_path(ingredient)}'][data-turbo-frame='_top']", minimum: 1
    assert_select "button[data-turbo-frame='_top'][data-native-haptic='warning']", minimum: 1
    assert_select "[data-turbo='false']", 0
  end

  test "an ingredient's screen" do
    ingredient = ingredients(:one)
    get ingredient_path(ingredient), headers: NATIVE

    assert_select "[data-page-title='#{ingredient.ingredient}']"
    assert_select "[data-native-button][data-native-title='Actions'] [data-native-menu-item][data-native-title='Edit ingredient'][data-native-href='#{edit_ingredient_path(ingredient)}']"
    assert_select "[data-native-menu-item][data-native-click='#delete-ingredient']"
    assert_select "a[href='#{edit_ingredient_nutrition_fact_path(ingredient, ingredient.nutrition_fact)}'][data-turbo-frame='_top']"
    assert_select "[data-turbo='false']", 0
    assert_select "a", text: /Back/, count: 0
  end

  test "new and edited ingredients close the modal" do
    get new_ingredient_path, headers: NATIVE
    assert_select "[data-page-title='New ingredient']"
    assert_select "[data-turbo='false']", 0
    assert_select "turbo-frame#new_ingredient[target='_top']"
    assert_select "main form .native-hidden [type='submit']"

    post ingredients_path, params: { ingredient: { ingredient: "Saffron" } }, headers: NATIVE.merge("Accept" => STREAM)
    assert_redirected_to ingredient_url(Ingredient.find_by!(ingredient: "Saffron"))

    ingredient = ingredients(:one)
    get edit_ingredient_path(ingredient), headers: NATIVE
    assert_select "turbo-frame#ingredient[target='_top']"
    patch ingredient_path(ingredient), params: { ingredient: { brand: "Acme" } }, headers: NATIVE
    assert_redirected_to turbo_refresh_historical_location_url

    patch ingredient_nutrition_fact_path(ingredient), params: { nutrition_fact: { calories: 90 } }, headers: NATIVE
    assert_redirected_to turbo_refresh_historical_location_url
  end

  test "deleting an ingredient from its own screen goes back; from the list it reloads it" do
    saffron = Ingredient.create!(household: households(:one), ingredient: "Saffron")
    delete ingredient_path(saffron), headers: NATIVE.merge("Accept" => STREAM, "Referer" => ingredient_url(saffron))
    assert_redirected_to turbo_recede_historical_location_url

    thyme = Ingredient.create!(household: households(:one), ingredient: "Thyme")
    delete ingredient_path(thyme), headers: NATIVE.merge("Accept" => STREAM, "Referer" => ingredients_url)
    assert_redirected_to turbo_refresh_historical_location_url
  end

  # --- Tags, steps, imports ---

  test "recipe tags: New tag for admins, and the form closes on save" do
    get tags_path, headers: NATIVE
    assert_select "[data-page-title='Recipe tags']"
    assert_select "[data-native-fab][data-native-href='#{new_tag_path}']"

    get new_tag_path, headers: NATIVE
    assert_select "[data-page-title='New tag']"
    assert_select "main form .native-hidden [type='submit']"

    post tags_path, params: { tag: { tag: "Brunch", color: "#7a8f62" } }, headers: NATIVE
    assert_redirected_to turbo_refresh_historical_location_url

    sign_in users(:two) # bob, limited
    get tags_path, headers: NATIVE
    assert_select "[data-native-fab]", 0
  end

  test "a step's form is a modal on its own page but stays inline in the recipe's frame" do
    get new_recipe_step_path(@recipe), headers: NATIVE
    assert_select "[data-page-title='Add step']"
    assert_select "turbo-frame#new_recipe_step[target='_top']"
    assert_select "main form .native-hidden [type='submit']"

    get new_recipe_step_path(@recipe), headers: NATIVE.merge("Turbo-Frame" => "new_recipe_step")
    assert_select "turbo-frame#new_recipe_step:not([target])"
    assert_select ".native-hidden [type='submit']", 0

    post recipe_steps_path(@recipe), params: { step: { content: "Boil." } }, headers: NATIVE.merge("Accept" => STREAM)
    assert_redirected_to turbo_refresh_historical_location_url

    post recipe_steps_path(@recipe), params: { step: { content: "Drain." } },
                                     headers: NATIVE.merge("Accept" => STREAM, "Turbo-Frame" => "new_recipe_step")
    assert_equal "text/vnd.turbo-stream.html", response.media_type
  end

  test "importing a recipe: the bar's Import clicks the visible tab's submit" do
    get new_recipe_import_path, headers: NATIVE

    assert_select "[data-page-title='Import a recipe']"
    assert_select "[data-native-submit-button][data-native-title='Import'][data-native-click=?]",
                  "main [data-tabs-target='panel']:not(.hidden) form [type='submit']"
    assert_select "#url-panel form [type='submit'].native-hidden"
    assert_select "#file-panel form [type='submit'].native-hidden"
  end

  test "an import's progress page stays in the import modal" do
    job = users(:one).recipe_import_jobs.create!(url: "https://example.com/r", status: :pending, progress: 0, total_steps: 5)
    get recipe_import_path(job), headers: NATIVE

    assert_select "[data-native-presentation='modal']"
    assert_equal "modal", response.headers["Native-Presentation"]
    assert_select "[data-page-title='Import a recipe']"
  end

  # --- The website is unchanged ---

  test "on the web the recipes page keeps its tabs, frames and buttons" do
    get recipes_path

    assert_select "[data-native-fab]", 0
    assert_select "a[data-turbo-action]", 0
    assert_select "turbo-frame#collections-index[src='#{collections_path}']"
    assert_select "turbo-frame#ingredients-index[src='#{ingredients_path}']"
    assert_select "a[href='#{new_recipe_import_path}']"
    assert_select "title", "HomemakersHaven"
  end

  test "on the web the lists and pages still open in their frames, with turbo: false links" do
    get ingredients_path
    assert_select "a[href='#{ingredient_path(ingredients(:one))}'][data-turbo-frame='ingredient']", minimum: 1
    assert_select "a[href='#{new_ingredient_path}'][data-turbo='false']"
    assert_select "button[data-turbo='false']", minimum: 1

    get new_ingredient_path
    assert_select "div[data-turbo='false'] turbo-frame#new_ingredient:not([target])"

    get collections_path
    assert_select "a[href='#{collection_path(collections(:one))}'][data-turbo-frame='collection']"
    assert_select "a[href='#{new_collection_path}'][data-turbo='false']", minimum: 1

    get recipe_path(@recipe)
    assert_select "a", text: /Back to recipes/
  end

  test "on the web favouriting and the step form still answer with streams" do
    patch toggle_favorite_recipe_path(@recipe), headers: { "Accept" => STREAM }
    assert_equal "text/vnd.turbo-stream.html", response.media_type

    post recipe_steps_path(@recipe), params: { step: { content: "Boil." } }, headers: { "Accept" => STREAM }
    assert_equal "text/vnd.turbo-stream.html", response.media_type
  end

  test "on the web deleting and saving redirect as before" do
    delete recipe_path(@recipe), headers: { "Referer" => recipe_url(@recipe) }
    assert_redirected_to recipes_url

    patch collection_path(collections(:one)), params: { collection: { title: "Weeknights" } }
    assert_redirected_to collection_url(collections(:one))

    post tags_path, params: { tag: { tag: "Brunch", color: "#7a8f62" } }
    assert_redirected_to tags_url
  end
end
