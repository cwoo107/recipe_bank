require "test_helper"

class ChoreSheetTest < ActiveSupport::TestCase
  setup do
    @household = households(:one)
    chore = chores(:one) # "Take out trash", Bob, in Chores
    chore.update!(default_weekday: 2)
    chore.chore_tasks.create!(name: "Rinse bins")
    chore.chore_tasks.create!(name: "Wheel to curb")
  end

  test "the CSV export has a header row and a readable row per chore, as UTF-8 Excel opens" do
    csv = ChoreSheet.from_chores(@household.chores).to_csv

    assert csv.start_with?("﻿")
    rows = CSV.parse(csv.delete_prefix("﻿"))
    assert_equal ChoreSheet::HEADERS, rows.first
    assert_equal [ "Take out trash", "Chores", "Weekly", "Bins to the curb", "Bob", "Tuesday", "Rinse bins; Wheel to curb" ], rows.second
  end

  test "cells that would run as formulas are neutralised" do
    %w[=SUM(A1) +1 -1 @cmd].each { |text| assert_equal "'#{text}", ChoreSheet.neutralize(text) }
    assert_equal "'\tx", ChoreSheet.neutralize("\tx")
    assert_equal "Plain", ChoreSheet.neutralize("Plain")
    assert_nil ChoreSheet.neutralize(nil)

    chores(:one).update!(name: "=HYPERLINK(\"http://evil\")", description: "@SUM(1)")
    row = CSV.parse(ChoreSheet.from_chores(@household.chores).to_csv.delete_prefix("﻿")).second
    assert_equal "'=HYPERLINK(\"http://evil\")", row[0]
    assert_equal "'@SUM(1)", row[3]
  end

  test "the Excel export is a real .xlsx with the same rows, nothing typed as a formula" do
    data = ChoreSheet.from_chores(@household.chores).to_xlsx
    chores(:one).update!(name: "=1+1")
    formula = ChoreSheet.from_chores(@household.chores).to_xlsx

    assert_equal "xlsx", ChoreSheet.format_of(data)
    sheet = ChoreSheet.read(data, format: "xlsx")
    assert_equal ChoreSheet::HEADERS, sheet.headers
    assert_equal [ "Take out trash", "Chores", "Weekly", "Bins to the curb", "Bob", "Tuesday", "Rinse bins; Wheel to curb" ], sheet.rows.first
    assert_not_includes Zip::InputStream.open(StringIO.new(formula)) { |zip| content = +""; while (entry = zip.get_next_entry) do content << zip.read if entry.name.include?("sheet") end; content }, "<f>"
  end

  test "the blank template is just the headers" do
    assert_equal [ ChoreSheet::HEADERS ], CSV.parse(ChoreSheet.blank.to_csv.delete_prefix("﻿"))
  end

  test "tasks are split on semicolons or line breaks" do
    assert_equal [ "a", "b", "c" ], "a; b\nc;".split(ChoreSheet::TASK_SPLIT).reject(&:empty?)
  end
end
