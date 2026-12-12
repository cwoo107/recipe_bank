require "test_helper"
require_relative "../support/fake_network"

class ChoreImportsControllerTest < ActionDispatch::IntegrationTest
  include FakeNetwork

  SHEET = "https://docs.google.com/spreadsheets/d/1AbCdEfGhIjKlMnOpQrStUvWxYz0123456789/edit#gid=0".freeze

  setup do
    @household = households(:one)
    sign_in users(:one)
  end

  def upload(name = "chores.csv", content_type = "text/csv")
    fixture_file_upload(name, content_type)
  end

  def started_import
    post chore_imports_url, params: { file: upload }
    @household.chore_imports.last
  end

  test "the chart links admins to Import" do
    get weekly_chores_url
    assert_select "a[href='#{new_chore_import_path}']", text: /Import/
  end

  test "the upload page offers a file, a Google Sheets link and the template" do
    get new_chore_import_url

    assert_response :success
    assert_select "input[type=file][name=file]"
    assert_select "input[name=sheet_url]"
    assert_select "a[href='#{chore_export_path(format: :csv, blank: 1)}']"
    assert_select "a[href='#{chore_export_path(format: :xlsx, blank: 1)}']"
  end

  test "uploading a file goes on to matching its columns, guessed from the headers" do
    assert_difference("ChoreImport.count") { post chore_imports_url, params: { file: upload } }
    import = ChoreImport.last
    assert_redirected_to edit_chore_import_url(import)
    assert_equal [ @household, users(:one), "chores.csv", "csv" ], [ import.household, import.user, import.source_filename, import.source_format ]

    follow_redirect!
    assert_response :success
    assert_select "select[name='mapping[name]'] option[selected][value='0']", text: "Chore"
    assert_select "select[name='mapping[frequency]'] option[selected][value='2']", text: "How often"
    assert_select "#chore_import_sample tbody tr", count: 3
    assert_select "#chore_import_sample", text: /Vacuum living room/
  end

  test "a file that isn't CSV or Excel is turned away" do
    assert_no_difference("ChoreImport.count") { post chore_imports_url, params: { file: upload("chores.xls", "application/vnd.ms-excel") } }
    assert_response :unprocessable_entity
    assert_select "body", text: /isn't supported/

    # Judged by contents, whatever the browser says it is.
    png = Rack::Test::UploadedFile.new(StringIO.new("\x89PNG\r\n\x1A\n\x00\x00".b), "text/csv", original_filename: "chores.csv")
    assert_no_difference("ChoreImport.count") { post chore_imports_url, params: { file: png } }
    assert_response :unprocessable_entity

    post chore_imports_url
    assert_redirected_to new_chore_import_url
  end

  test "a Google Sheets link is read through its CSV export" do
    with_fake_network(http_response(200, body: "Chore,How often\nSweep porch,monthly\n")) do |http|
      assert_difference("ChoreImport.count") { post chore_imports_url, params: { sheet_url: SHEET } }
      assert_match %r{\A/spreadsheets/d/\w+/export\?format=csv&gid=0\z}, http.requests.first.path
    end
    assert_equal [ "Sweep porch" ], ChoreImport.last.rows.map(&:name)
  end

  test "a Google Sheet that isn't shared says how to share it" do
    with_fake_network(http_response(200, body: file_fixture("google_sheet_not_shared.html").read)) do
      assert_no_difference("ChoreImport.count") { post chore_imports_url, params: { sheet_url: SHEET } }
    end
    assert_response :unprocessable_entity
    assert_select "body", text: /Anyone with the link/
  end

  test "only Google Sheets links are fetched" do
    with_fake_network do |http|
      post chore_imports_url, params: { sheet_url: "http://169.254.169.254/latest/meta-data" }
      assert_empty http.requests
    end
    assert_response :unprocessable_entity
    assert_select "body", text: /doesn't look like a Google Sheets link/
  end

  test "the mapping step saves the columns and goes on to the preview" do
    import = started_import

    patch chore_import_url(import), params: { mapping: { name: "0", category: "1", frequency: "2" } }
    assert_redirected_to chore_import_url(import)
    assert_equal({ "name" => 0, "category" => 1, "frequency" => 2 }, import.reload.mapping.compact)

    patch chore_import_url(import), params: { mapping: { name: "", category: "1" } }
    assert_response :unprocessable_entity
    assert_select "[role=alert]", text: /name/
  end

  test "the preview lists what's added, what's skipped and the warnings" do
    import = started_import
    get chore_import_url(import)

    assert_response :success
    assert_select "#chore_import_additions tbody tr", count: 4
    assert_select "#chore_import_additions", text: /No one called "Zed"/
    assert_select "#chore_import_additions", text: /set to Weekly/
    assert_select "#chore_import_skipped tbody tr", count: 3
    assert_select "#chore_import_skipped", text: /Already on the chart in Chores/
    assert_select "form[action='#{chore_import_confirmation_path(import)}'] button", text: "Import 4 chores"
  end

  test "confirming adds the chores and lands on the chart with a summary" do
    import = started_import

    assert_difference("@household.chores.count", 4) { post chore_import_confirmation_url(import) }
    assert_redirected_to weekly_chores_url(view: "table")
    assert_equal "Imported 4 chores, added 2 new categories and skipped 3. 2 chores had a value we couldn't use — check them on the chart.", flash[:notice]

    # Done once: a second submit or a revisit doesn't add anything.
    assert_no_difference("Chore.count") { post chore_import_confirmation_url(import) }
    get chore_import_url(import)
    assert_redirected_to weekly_chores_url(view: "table")
  end

  test "an upload that expired asks for it again" do
    import = started_import
    import.update_columns(source_file: nil)

    get edit_chore_import_url(import)
    assert_redirected_to new_chore_import_url
    assert_match(/expired/, flash[:alert])
    assert_no_difference("Chore.count") { post chore_import_confirmation_url(import) }
  end

  test "another household's import can't be seen, changed or confirmed" do
    import = started_import
    sign_in users(:three) # Carol, household two
    # A request that succeeds first, so Carol's sign-in is in the session
    # before the 404s (which don't write it).
    get new_chore_import_url

    get edit_chore_import_url(import)
    assert_response :not_found
    get chore_import_url(import)
    assert_response :not_found
    patch chore_import_url(import), params: { mapping: { name: "1" } }
    assert_response :not_found
    assert_no_difference("Chore.count") { post chore_import_confirmation_url(import) }
    assert_response :not_found
    assert_equal 1, import.reload.mapping["category"]
  end

  test "limited members can't import" do
    import = started_import
    sign_in users(:two) # Bob

    get weekly_chores_url
    assert_select "a[href='#{new_chore_import_path}']", count: 0

    get new_chore_import_url
    assert_redirected_to root_url
    assert_no_difference("ChoreImport.count") { post chore_imports_url, params: { file: upload } }
    get chore_import_url(import)
    assert_redirected_to root_url
    assert_no_difference("Chore.count") { post chore_import_confirmation_url(import) }
    assert_not import.reload.imported?
  end
end
