require "test_helper"

class ChoreImportTest < ActiveSupport::TestCase
  setup do
    @household = households(:one) # "Standard Cleaning" and "Chores"; "Take out trash" (Bob) in Chores
    @user = users(:one)
  end

  def upload(name, content_type = "text/csv")
    Rack::Test::UploadedFile.new(file_fixture(name), content_type)
  end

  def start(name = "chores.csv", content_type = "text/csv")
    ChoreImport.start(household: @household, user: @user, file: upload(name, content_type))
  end

  def csv_import(text)
    file = Rack::Test::UploadedFile.new(StringIO.new(text), "text/csv", original_filename: "chores.csv")
    ChoreImport.start(household: @household, user: @user, file:)
  end

  # ── Mapping ──

  test "columns are matched to fields by their headers" do
    import = start

    assert_equal({ "name" => 0, "category" => 1, "frequency" => 2, "description" => 3, "assignee" => 4, "day" => 5, "tasks" => 6 },
                 import.mapping)
  end

  test "header matching is forgiving, and leaves a column for one field at most" do
    import = csv_import("Title,Chore Category,Repeats,Assigned To,Day of week,Task list,Colour\nX,Y,weekly,,,,\n")
    assert_equal({ "name" => 0, "category" => 1, "frequency" => 2, "description" => nil, "assignee" => 3, "day" => 4, "tasks" => 5 },
                 import.mapping)

    import = csv_import("Task name,Tasks\nX,a;b\n")
    assert_equal 0, import.mapping["name"]
    assert_equal 1, import.mapping["tasks"]
  end

  test "an .xlsx is read too" do
    import = start("chores.xlsx")

    assert_equal "xlsx", import.source_format
    assert_equal [ "Task name", "Category", "Frequency", "Assigned to" ], import.sheet.headers
    assert_equal({ "name" => 0, "category" => 1, "frequency" => 2, "assignee" => 3 }, import.mapping.compact)
    assert_equal [ "biweekly", "daily" ], import.rows.map(&:frequency)
  end

  test "the mapping needs a name column" do
    import = start

    assert_not import.update_mapping("category" => "1")
    assert_includes import.errors.full_messages.to_sentence, "name"

    assert import.update_mapping("name" => "0", "frequency" => "2", "tasks" => "99")
    assert_equal({ "name" => 0, "frequency" => 2 }, import.reload.mapping.compact)
  end

  # ── Preview ──

  test "the preview says what's added, what's skipped and why" do
    rows = start.rows
    added, skipped = rows.partition { |row| !row.skipped? }

    assert_equal [ "Vacuum living room", "Water plants", "Clean gutters", "Descale kettle" ], added.map(&:name)
    assert_equal({ 3 => "Already on the chart in Chores", 6 => "No name", 7 => "Appears earlier in this file" },
                 skipped.to_h { |row| [ row.line, row.skip_reason ] })

    vacuum, plants, gutters, kettle = added
    assert_equal [ "Living Room", true, "weekly", 6, household_members(:one) ], [ vacuum.category_name, vacuum.new_category, vacuum.frequency, vacuum.weekday, vacuum.assignee ]
    assert_equal [ "Move chairs", "Vacuum rug" ], vacuum.tasks
    assert_empty vacuum.warnings

    assert_equal [ "biweekly", 3, nil ], [ plants.frequency, plants.weekday, plants.assignee ]
    assert_match(/No one called "Zed"/, plants.warnings.sole)

    assert_equal "weekly", gutters.frequency
    assert_match(/Frequency "whenever" not recognised, so it's set to Weekly/, gutters.warnings.sole)

    assert_nil kettle.category_name
    assert_equal household_members(:alice), kettle.assignee
  end

  test "frequencies are read from keys, labels and common wording" do
    {
      "daily" => "daily", "Every day" => "daily", "WEEKLY" => "weekly", "once a week" => "weekly",
      "Every 2 weeks" => "biweekly", "fortnightly" => "biweekly", "bi-weekly" => "biweekly", "2 wks" => "biweekly",
      "monthly" => "monthly", "Qtrly" => "quarterly", "every 3 months" => "quarterly",
      "Every 6 months" => "semiannually", "twice a year" => "semiannually", "yearly" => "annually", "Annual" => "annually",
      "" => "weekly"
    }.each do |value, frequency|
      row = ChoreImport::Row.new(line: 2, values: { "name" => "X", "frequency" => value.presence }, lookup: ChoreImport::Row::Lookup.new(@household))
      assert_equal frequency, row.frequency, value
      assert_empty row.warnings, value
    end
  end

  test "days are read from full and short names, and only kept for weekly and every-2-weeks chores" do
    lookup = ChoreImport::Row::Lookup.new(@household)
    { "Monday" => 1, "mon" => 1, "Tues" => 2, "tu" => 2, "Weds" => 3, "thurs" => 4, "Fri." => 5, "Saturdays" => 6, "SUN" => 0 }.each do |value, weekday|
      assert_equal weekday, ChoreImport::Row.new(line: 2, values: { "name" => "X", "day" => value }, lookup:).weekday, value
    end

    unknown = ChoreImport::Row.new(line: 2, values: { "name" => "X", "day" => "Someday" }, lookup:)
    assert_nil unknown.weekday
    assert_match(/not recognised/, unknown.warnings.sole)

    monthly = ChoreImport::Row.new(line: 2, values: { "name" => "X", "frequency" => "monthly", "day" => "Monday" }, lookup:)
    assert_nil monthly.weekday
    assert_match(/Only weekly and every-2-weeks/, monthly.warnings.sole)
  end

  test "existing categories and chores match whatever the case" do
    rows = csv_import("Name,Category\nTAKE OUT TRASH,CHORES\nTake out trash,Standard cleaning\n").rows

    assert_equal "Already on the chart in Chores", rows.first.skip_reason
    assert_not rows.second.skipped?
    assert_equal "Standard Cleaning", rows.second.category_name
    assert_not rows.second.new_category
  end

  # ── Import ──

  test "importing adds the chores, their tasks and new categories, and changes nothing that was there" do
    import = start
    existing = chores(:one)

    result = nil
    assert_difference -> { @household.chores.count } => 4, -> { @household.chore_categories.count } => 2, -> { ChoreTask.count } => 2 do
      result = import.import!
    end

    assert_equal({ created: 4, skipped: 3, categories: 2, warnings: 2 }, result)
    assert_equal existing.attributes.except("updated_at"), existing.reload.attributes.except("updated_at")

    vacuum = @household.chores.find_by!(name: "Vacuum living room")
    assert_equal [ "Living Room", "weekly", 6, Date.current.beginning_of_week, "Bob", "Under the sofa too" ],
                 [ vacuum.chore_category.name, vacuum.frequency, vacuum.default_weekday, vacuum.default_weekday_started_on, vacuum.assignee.name, vacuum.description ]
    assert_equal [ "Move chairs", "Vacuum rug" ], vacuum.chore_tasks.map(&:name)
    assert_equal 2, @household.chores.joins(:chore_category).where(chore_categories: { name: "Garden" }).count

    assert import.reload.imported?
    assert_nil import.source_file
  end

  test "an import can't be applied twice" do
    import = start
    assert import.import!
    assert_no_difference("Chore.count") { assert_nil import.import! }
  end

  test "a failure part way adds nothing" do
    import = start
    ChoreTask.define_method(:save!) { |*| raise ActiveRecord::RecordInvalid, self }
    assert_no_difference([ "Chore.count", "ChoreCategory.count" ]) do
      assert_raises(ActiveRecord::RecordInvalid) { import.import! }
    end
    assert_not import.reload.imported?
  ensure
    ChoreTask.send(:remove_method, :save!)
  end

  test "an export imports straight back, every column matched" do
    chore = chores(:one)
    chore.update!(default_weekday: 2, description: "=cmd|' /C calc'!A0")
    chore.chore_tasks.create!(name: "Rinse bins")
    chore.chore_tasks.create!(name: "Wheel to curb")
    @household.chores.create!(name: "Dust shelves", frequency: "semiannually", chore_category: chore_categories(:standard_cleaning_one))

    exported = ChoreSheet.from_chores(@household.chores)
    other = households(:two)

    [ [ exported.to_csv, "text/csv", "chores.csv" ], [ exported.to_xlsx, Mime[:xlsx].to_s, "chores.xlsx" ] ].each do |data, type, filename|
      file   = Rack::Test::UploadedFile.new(StringIO.new(data), type, original_filename: filename)
      import = ChoreImport.start(household: other, user: users(:three), file:)

      assert_equal ChoreImport::FIELDS.keys.each_with_index.to_h, import.mapping, filename
      rows = import.rows
      assert rows.none?(&:skipped?), filename
      trash = rows.find { |row| row.name == "Take out trash" }
      assert_equal [ "Chores", "weekly", 2, [ "Rinse bins", "Wheel to curb" ], "=cmd|' /C calc'!A0" ],
                   [ trash.category_name, trash.frequency, trash.weekday, trash.tasks, trash.description ], filename
      assert_equal "semiannually", rows.find { |row| row.name == "Dust shelves" }.frequency
      # Bob isn't in household two, so that chore would come in unassigned.
      assert_match(/No one called "Bob"/, trash.warnings.sole)

      # …and back into the household it came from, everything's a duplicate.
      file.rewind
      assert ChoreImport.start(household: @household, user: @user, file:).rows.all?(&:skipped?), filename
    end
  end

  # ── Checks on the way in ──

  test "files that aren't CSV or Excel are refused" do
    error = assert_raises(ChoreImport::Invalid) { start("chores.xls", "application/vnd.ms-excel") }
    assert_match(/\.xls.*isn't supported/, error.message)

    image = Rack::Test::UploadedFile.new(StringIO.new("\x89PNG\r\n\x1A\n\x00\x00".b), "image/png", original_filename: "chores.csv")
    error = assert_raises(ChoreImport::Invalid) { ChoreImport.start(household: @household, user: @user, file: image) }
    assert_match(/Upload a \.csv or \.xlsx/, error.message)
  end

  test "too large, too many rows, or no rows at all is refused" do
    big = Rack::Test::UploadedFile.new(StringIO.new("Name\n" + "x" * ChoreImport::MAX_FILE_SIZE), "text/csv", original_filename: "big.csv")
    assert_match(/too large/, assert_raises(ChoreImport::Invalid) { ChoreImport.start(household: @household, user: @user, file: big) }.message)

    error = assert_raises(ChoreImport::Invalid) { csv_import("Name\n" + "Chore\n" * (ChoreImport::MAX_ROWS + 1)) }
    assert_match(/501 rows.*500/, error.message)
    assert csv_import("Name\n" + "Chore\n" * ChoreImport::MAX_ROWS).persisted?

    assert_match(/no chores/, assert_raises(ChoreImport::Invalid) { csv_import("Name,Category\n\n,\n") }.message)
    assert_match(/empty/, assert_raises(ChoreImport::Invalid) { csv_import("") }.message)
  end

  test "a semicolon-separated CSV from European Excel, in Windows-1252, is read" do
    import = csv_import("Name;Category\nCaf\xE9 floor;Kitchen\n".b)
    assert_equal "Café floor", import.rows.first.name
    assert_equal "Kitchen", import.rows.first.category_name
  end
end
