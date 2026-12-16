require "test_helper"

# The To-Do List and its forms in the iOS / Android app (Ruby Native,
# Advanced Mode) — see NativeHelper, NativeNavigation and native_meals_test —
# and proof the website doesn't change.
class NativeTodosTest < ActionDispatch::IntegrationTest
  NATIVE = { "User-Agent" => "Ruby Native iOS" }.freeze
  STREAM_OR_HTML = "text/vnd.turbo-stream.html, text/html, application/xhtml+xml".freeze

  setup do
    @todo = todos(:one) # household :one, by alice
    sign_in users(:one) # alice, an admin
  end

  test "the board's bar: title, More menu items and the New to-do button, with no web dialogs" do
    get todos_path, headers: NATIVE

    assert_select "[data-native-navbar]", 1
    assert_select "[data-page-title='To-Dos']"
    assert_select "[data-native-menu-item][data-native-title='Print to-dos']"
    assert_select "[data-native-menu-item][data-native-title='Manage tags'][data-native-href=?]", todo_tags_path
    assert_select "[data-native-fab][data-native-href=?]", new_todo_path
    assert_select ".native-hidden h1"
    # The web dialogs' frames (which load eagerly) aren't on the page.
    assert_select "turbo-frame[id^='new_todo']", 0
    assert_select "turbo-frame#todo_tags", 0
    assert_select "a[href=?][data-native-haptic='selection']", new_todo_path(status: "in_progress")
  end

  test "tapping a card opens the to-do's edit page" do
    get todos_path, headers: NATIVE

    assert_select "a[data-tap-edit-target='edit'][href=?]", edit_todo_path(@todo)
    assert_select "turbo-frame#edit_todo_#{@todo.id}", 0
  end

  test "limited members can add their own to-dos but get no admin menu items" do
    sign_in users(:two) # bob, limited
    get todos_path, headers: NATIVE

    assert_select "[data-native-fab][data-native-href=?]", new_todo_path
    assert_select "[data-native-menu-item][data-native-title='Manage tags']", 0
    assert_select "[data-native-menu-item][data-native-title='Print to-dos']"
    assert_select "a[href=?]", edit_todo_path(@todo), 0 # alice's, not his
  end

  test "new is a native modal with one form and Save in the bar" do
    get new_todo_path(status: "in_progress"), headers: NATIVE

    assert_select "[data-native-form]", 1
    assert_select "[data-page-title='New to-do']"
    assert_select "[data-native-submit-button][data-native-title='Save'][data-native-click=?]", "main form [type='submit']"
    assert_select "main form", 1
    assert_select "turbo-frame#new_todo[target='_top']"
    assert_select "main form .native-hidden [type='submit']"
    assert_select "select[name='todo[status]'] option[selected][value='in_progress']"
  end

  test "edit is a native modal with Delete, and Save names the to-do form" do
    get edit_todo_path(@todo), headers: NATIVE

    assert_select "[data-page-title='Edit to-do']"
    assert_select "[data-native-submit-button][data-native-click=?]", "main form:not(.button_to) [type='submit']"
    assert_select "form.button_to[action=?] [data-native-haptic='warning']", todo_path(@todo)
  end

  test "creating, saving and deleting from the modal close it and reload the board" do
    assert_difference("Todo.count") do
      post todos_path, params: { todo: { title: "Fix the gate", priority: "medium", status: "todo" } },
                       headers: NATIVE.merge("Accept" => STREAM_OR_HTML)
    end
    assert_redirected_to turbo_refresh_historical_location_url

    patch todo_path(@todo), params: { todo: { title: "Trash" } }, headers: NATIVE.merge("Accept" => STREAM_OR_HTML)
    assert_redirected_to turbo_refresh_historical_location_url

    assert_difference("Todo.count", -1) do
      delete todo_path(@todo), headers: NATIVE.merge("Accept" => STREAM_OR_HTML)
    end
    assert_redirected_to turbo_refresh_historical_location_url

    get todos_path, headers: NATIVE
    assert_select "[data-native-toast][data-native-toast-message='To-do deleted.']", 1
  end

  test "a web dialog's frame in the app (the dashboard's Up next) still gets its stream" do
    get edit_todo_path(@todo), headers: NATIVE.merge("Turbo-Frame" => "edit_todo_#{@todo.id}")
    assert_select "turbo-frame#edit_todo_#{@todo.id}:not([target])"
    assert_select "form [type='submit']"
    assert_select ".native-hidden [type='submit']", 0

    patch todo_path(@todo), params: { todo: { title: "Trash" } },
                            headers: NATIVE.merge("Accept" => STREAM_OR_HTML, "Turbo-Frame" => "edit_todo_#{@todo.id}")
    assert_equal "text/vnd.turbo-stream.html", response.media_type
  end

  test "tags page has a title" do
    get todo_tags_path, headers: NATIVE
    assert_select "[data-page-title='Tags']"
  end

  # --- The website is unchanged ---

  test "on the web: dialogs, per-column frames and streams as before" do
    get todos_path
    assert_select "[data-native-fab]", 0
    assert_select "turbo-frame#new_todo[src]"
    assert_select "turbo-frame#new_todo_in_progress[src]"
    assert_select "turbo-frame#edit_todo_#{@todo.id}[src]"
    assert_select "title", "To Dos"

    get new_todo_path(status: "done")
    assert_select "main form", 2
    assert_select "turbo-frame#new_todo:not([target])"

    post todos_path, params: { todo: { title: "Fix the gate", priority: "medium", status: "todo" } },
                     headers: { "Accept" => STREAM_OR_HTML }
    assert_equal "text/vnd.turbo-stream.html", response.media_type

    delete todo_path(@todo), headers: { "Accept" => STREAM_OR_HTML }
    assert_equal "text/vnd.turbo-stream.html", response.media_type
  end

  test "on the web a plain HTML save still redirects to the board without a notice" do
    patch todo_path(@todo), params: { todo: { title: "Trash" } }
    assert_redirected_to todos_path
    assert_nil flash[:notice]
  end
end
