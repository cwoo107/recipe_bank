# A spreadsheet of chores being added to the Chore Chart, in steps: upload a
# .csv or .xlsx (or paste a Google Sheets link), match its columns to chore
# fields (#mapping, guessed from the headers by #suggested_mapping), preview
# what'll be added and what won't (#rows), then #import! it.
#
# An import only ever adds: new chores, their tasks, and any categories they
# name that don't exist yet. Nothing already on the chart is changed. The
# uploaded file waits in source_file between steps (like a receipt scan's)
# and is cleared once imported, or by PurgeStaleUploadsJob if it never is.
class ChoreImport < ApplicationRecord
  belongs_to :household
  belongs_to :user

  MAX_FILE_SIZE = 2.megabytes
  MAX_ROWS      = 500
  FORMATS       = %w[csv xlsx].freeze

  # Each chore field, and the column headers that suggest it (compared
  # lowercased, with punctuation as spaces). Name is the only one required.
  FIELDS = {
    "name"        => { label: "Name",        headers: [ "name", "chore", "chore name", "task", "task name", "title", "item", "job", "to do", "todo" ] },
    "category"    => { label: "Category",    headers: [ "category", "chore category", "group", "area", "room", "section", "type", "list" ] },
    "frequency"   => { label: "Frequency",   headers: [ "frequency", "how often", "often", "repeat", "repeats", "recurrence", "recurring", "interval", "schedule", "cadence", "every" ] },
    "description" => { label: "Description", headers: [ "description", "notes", "note", "details", "detail", "instructions", "info", "comments", "comment" ] },
    "assignee"    => { label: "Assignee",    headers: [ "assignee", "assigned to", "assigned", "who", "person", "owner", "member", "responsible", "done by" ] },
    "day"         => { label: "Day",         headers: [ "day", "weekday", "day of week", "day of the week", "default day", "when" ] },
    "tasks"       => { label: "Tasks",       headers: [ "tasks", "steps", "subtasks", "sub tasks", "checklist", "task list" ] }
  }.freeze

  scope :pending, -> { where(imported_at: nil) }

  validates :source_format, inclusion: { in: FORMATS }

  # Raised from .start with a message fit to show.
  class Invalid < StandardError; end

  # A new import from an uploaded file or a Google Sheets link, checked
  # (type, size, rows) before it's saved, and with its columns pre-matched.
  def self.start(household:, user:, file: nil, sheet_url: nil)
    data, filename = file ? read_upload(file) : read_google_sheet(sheet_url)
    format = ChoreSheet.format_of(data)
    raise Invalid, "That file type isn't supported. Upload a .csv or .xlsx file (in Excel or Numbers, use Save As or Export)." unless format

    import = household.chore_imports.new(user:, source_file: data, source_filename: filename, source_format: format)
    sheet  = import.sheet
    raise Invalid, "That file has headers but no chores under them." if sheet.rows.empty?
    raise Invalid, "That file has #{sheet.rows.size} rows — the most one import can take is #{MAX_ROWS}. Split it into smaller files." if sheet.rows.size > MAX_ROWS

    import.mapping = import.suggested_mapping
    import.save!
    import
  rescue ChoreSheet::Error, GoogleSheetLink::Error => e
    raise Invalid, e.message
  end

  def self.read_upload(file)
    raise Invalid, "That file is too large — the limit is #{MAX_FILE_SIZE / 1.megabyte} MB." if file.size > MAX_FILE_SIZE
    raise Invalid, "Excel's older .xls format isn't supported — open it in Excel and save it as .xlsx or .csv." if File.extname(file.original_filename.to_s).casecmp?(".xls")

    [ file.read, File.basename(file.original_filename.to_s).first(255) ]
  end

  def self.read_google_sheet(url)
    link = GoogleSheetLink.new(url)
    raise Invalid, GoogleSheetLink::NOT_A_SHEET unless link.valid?

    [ link.fetch(max_bytes: MAX_FILE_SIZE), "Google Sheet" ]
  end
  private_class_method :read_upload, :read_google_sheet

  def sheet
    @sheet ||= ChoreSheet.read(source_file, format: source_format)
  end

  def expired? = source_file.nil? && imported_at.nil?
  def imported? = imported_at.present?

  # The column (index) best matching each field's headers, a column per
  # field at most — exact header matches first, then headers containing
  # one of the field's words (longest match wins, so "Chore category" goes
  # to Category rather than Name).
  def suggested_mapping
    headers = sheet.headers.map { |header| normalize(header) }
    scores  = FIELDS.flat_map do |field, config|
      headers.each_with_index.filter_map do |header, column|
        score = config[:headers].map { |word| header_score(header, word) }.max
        [ score, field, column ] if score.positive?
      end
    end

    taken = Set.new
    scores.sort_by { |score, field, column| [ -score, FIELDS.keys.index(field), column ] }
          .each_with_object(FIELDS.keys.index_with { nil }) do |(_, field, column), mapping|
      next if mapping[field] || taken.include?(column)
      mapping[field] = column
      taken << column
    end
  end

  # { "name" => 0, "category" => nil, … } — nil for a field left unmapped.
  def column_for(field)
    column = mapping.to_h[field]
    column if column.is_a?(Integer) && column.between?(0, sheet.headers.size - 1)
  end

  # Sets the mapping from the mapping step's selects (column index strings,
  # blank for none). Returns false (with an error) without a Name column.
  def update_mapping(params)
    params = params.to_h.stringify_keys
    self.mapping = FIELDS.keys.index_with do |field|
      column = Integer(params[field].to_s, exception: false)
      column if column && column.between?(0, sheet.headers.size - 1)
    end
    return save if mapping["name"]

    errors.add(:base, "Pick the column with each chore's name.")
    false
  end

  def mapped? = column_for("name").present?

  # A Row per line of the file, each either to be created or skipped (with
  # why), plus any warnings — worked out fresh each time from the chart as
  # it is now.
  def rows
    lookup = Row::Lookup.new(household)
    seen   = Set.new
    sheet.rows.each_with_index.map do |cells, index|
      values = FIELDS.keys.index_with { |field| (column = column_for(field)) && cells[column] }
      row = Row.new(line: index + 2, values:, lookup:)
      if row.skip_reason.nil? && !seen.add?(row.key)
        row.skip_reason = "Appears earlier in this file"
      end
      row
    end
  end

  # Adds every row that isn't skipped, all in one transaction, and clears
  # the upload. Claimed first, so a second submit (another tab, a double
  # click) can't add everything twice. Returns a summary, or nil if it was
  # already imported.
  def import!
    transaction do
      claimed = self.class.where(id:, imported_at: nil).where.not(source_file: nil)
                    .update_all(imported_at: Time.current, updated_at: Time.current) == 1
      next unless claimed

      all_rows = rows
      to_add   = all_rows.reject(&:skipped?)
      categories = household.chore_categories.to_a.index_by { |category| category.name.downcase }
      created_categories = 0

      to_add.each do |row|
        category = row.category_name && (categories[row.category_name.downcase] ||= begin
          created_categories += 1
          household.chore_categories.create!(name: row.category_name)
        end)
        chore = household.chores.create!(row.chore_attributes.merge(chore_category: category))
        row.tasks.each { |task| chore.chore_tasks.create!(name: task) }
      end

      update_columns(source_file: nil)
      { created: to_add.size, skipped: all_rows.count(&:skipped?), categories: created_categories,
        warnings: to_add.count { |row| row.warnings.any? } }
    end
  end

  private

  def normalize(text)
    text.to_s.downcase.gsub(/[^a-z0-9]+/, " ").squish
  end

  # 100 for the header itself; otherwise, for a header containing the
  # word(s), more for a longer match.
  def header_score(header, word)
    return 100 if header == word
    header.match?(/\b#{Regexp.escape(word)}\b/) ? 10 + word.length : 0
  end
end
