require "test_helper"

class ChoreExportsControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in users(:one)
  end

  test "the chart downloads as CSV, only this household's chores" do
    get chore_export_url(format: :csv)

    assert_response :success
    assert_equal "text/csv", response.media_type
    assert_match(/attachment; filename="chores-#{Date.current.iso8601}.csv"/, response.headers["Content-Disposition"])
    rows = CSV.parse(response.body.dup.force_encoding("UTF-8").delete_prefix("﻿"))
    assert_equal ChoreSheet::HEADERS, rows.first
    assert_equal [ "Take out trash" ], rows.drop(1).map(&:first)
  end

  test "the chart downloads as Excel" do
    get chore_export_url(format: :xlsx)

    assert_response :success
    assert_equal Mime[:xlsx].to_s, response.media_type
    assert_equal "Take out trash", ChoreSheet.read(response.body, format: "xlsx").rows.first.first
  end

  test "exported text that would run as a formula is neutralised" do
    chores(:one).update!(name: "=IMPORTXML(\"http://evil\")", description: "+cmd")
    get chore_export_url(format: :csv)

    row = CSV.parse(response.body.dup.force_encoding("UTF-8").delete_prefix("﻿")).second
    assert_equal "'=IMPORTXML(\"http://evil\")", row[0]
    assert_equal "'+cmd", row[3]
  end

  test "the blank template is just the headers" do
    get chore_export_url(format: :csv, blank: 1)
    assert_match(/chore-import-template.csv/, response.headers["Content-Disposition"])
    assert_equal [ ChoreSheet::HEADERS ], CSV.parse(response.body.dup.force_encoding("UTF-8").delete_prefix("﻿"))
  end

  test "limited members can export too, and the chart offers it with the Google Sheets note" do
    sign_in users(:two)
    get chore_export_url(format: :csv)
    assert_response :success

    get weekly_chores_url
    assert_select "#chore_export_menu a[href='#{chore_export_path(format: :csv)}']"
    assert_select "#chore_export_menu a[href='#{chore_export_path(format: :xlsx)}']"
    assert_select "#chore_export_menu", text: /File > Import/
    assert_select "a[href='#{new_chore_import_path}']", count: 0
  end
end
