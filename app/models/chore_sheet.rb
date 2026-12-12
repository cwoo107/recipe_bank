require "csv"

# The Chore Chart as a spreadsheet: a header row and a row per chore, written
# out as CSV or Excel (the Chore Chart's Export) and read back in from either
# (ChoreImport). The export's own headers are what ChoreImport looks for, so
# an exported file imports straight back with every column matched.
#
#   ChoreSheet.from_chores(household.chores).to_csv
#   ChoreSheet.read(bytes, format: "xlsx").rows
class ChoreSheet
  class Error < StandardError; end

  HEADERS = %w[Name Category Frequency Description Assignee Day Tasks].freeze

  # A chore's tasks share one cell, separated by semicolons ("Rinse bins;
  # Wheel to curb"). Reading also splits on line breaks, for a sheet where
  # someone typed one task per line.
  TASK_SEPARATOR = "; ".freeze
  TASK_SPLIT     = /\s*[;\r\n]+\s*/

  # Spreadsheet apps run a cell starting with one of these as a formula
  # (CSV/formula injection), so exported text that starts with one gets a
  # leading apostrophe — shown as plain text, and stripped again on import.
  FORMULA_TRIGGERS = /\A[=+\-@\t\r]/

  XLSX_MAGIC = "PK\x03\x04".b.freeze
  # Unzipped, an .xlsx this size is far bigger than any 500-chore sheet;
  # anything larger is refused before it's opened (a "zip bomb").
  MAX_XLSX_UNZIPPED = 25.megabytes

  attr_reader :headers, :rows

  def initialize(headers, rows)
    @headers = headers
    @rows    = rows
  end

  # The household's chores, a row each, in Chore Chart order (category, then
  # name). Days are written as names (Monday), frequencies as their labels.
  def self.from_chores(chores)
    chores = chores.includes(:chore_category, :assignee, :chore_tasks)
                   .sort_by { |chore| [ chore.chore_category&.position || Float::INFINITY, chore.name.downcase ] }
    rows = chores.map do |chore|
      [
        chore.name,
        chore.chore_category&.name,
        chore.frequency_label,
        chore.description,
        chore.assignee&.name,
        chore.default_weekday && Date::DAYNAMES[chore.default_weekday],
        chore.chore_tasks.map(&:name).join(TASK_SEPARATOR).presence
      ]
    end
    new(HEADERS, rows)
  end

  # Just the header row — the downloadable template.
  def self.blank
    new(HEADERS, [])
  end

  # Reads an uploaded file's bytes. Blank rows are dropped; every cell is a
  # stripped string (or nil). Raises ChoreSheet::Error, with a message fit
  # to show, when the file can't be read.
  def self.read(data, format:)
    table = format == "xlsx" ? read_xlsx(data) : read_csv(data)
    table = table.map { |row| Array(row).map { |cell| clean_cell(cell) } }
                 .reject { |row| row.all?(&:nil?) }
    raise Error, "That file is empty." if table.empty?

    headers = table.first
    width   = table.map(&:size).max
    headers = Array.new(width) { |i| headers[i] || "Column #{i + 1}" }
    new(headers, table.drop(1).map { |row| Array.new(width) { |i| row[i] } })
  end

  # "csv" or "xlsx" for a file's bytes, or nil when it's neither — judged by
  # its contents (an .xlsx is a zip; a CSV is text), not by the name or the
  # type the browser claims for it.
  def self.format_of(data)
    return "xlsx" if data.b.start_with?(XLSX_MAGIC)
    "csv" if text?(data)
  end

  def to_csv
    # A byte-order mark so Excel opens it as UTF-8 rather than mangling
    # accented names.
    "﻿" + CSV.generate do |csv|
      csv << headers
      rows.each { |row| csv << row.map { |cell| self.class.neutralize(cell) } }
    end
  end

  def to_xlsx
    package = Axlsx::Package.new
    package.use_shared_strings = true
    package.workbook.add_worksheet(name: "Chores") do |sheet|
      bold = sheet.styles.add_style(b: true)
      wrap = sheet.styles.add_style(alignment: { wrap_text: true, vertical: :top })
      sheet.add_row headers, style: bold
      # Typed as strings, so nothing is ever run as a formula.
      rows.each { |row| sheet.add_row row.map { |cell| self.class.neutralize(cell) }, types: Array.new(row.size, :string), style: wrap }
      sheet.column_widths 28, 18, 16, 36, 14, 12, 48
    end
    package.to_stream.read
  end

  def self.neutralize(cell)
    cell.to_s.match?(FORMULA_TRIGGERS) ? "'#{cell}" : cell
  end

  # A cell as a stripped string, nil when blank. The apostrophe an export
  # puts before a would-be formula is taken back off.
  def self.clean_cell(cell)
    value = case cell
    when nil   then nil
    when Float then cell == cell.to_i ? cell.to_i.to_s : cell.to_s
    else cell.to_s
    end
    value = value&.strip&.sub(/\A'(?=[=+\-@])/, "")
    value.presence
  end

  def self.text?(data)
    return false if data.b.include?("\x00".b)
    utf8(data).valid_encoding?
  end

  # UTF-8 (with or without a byte-order mark), falling back to Windows-1252
  # — what Excel on Windows saves a "CSV" as.
  def self.utf8(data)
    text = data.dup.force_encoding(Encoding::UTF_8).delete_prefix("﻿")
    return text if text.valid_encoding?
    data.dup.force_encoding(Encoding::Windows_1252).encode(Encoding::UTF_8)
  rescue EncodingError
    text
  end

  def self.read_csv(data)
    text = utf8(data)
    CSV.parse(text, col_sep: sniff_separator(text), liberal_parsing: true)
  rescue CSV::MalformedCSVError
    raise Error, "That CSV file couldn't be read. Check it opens in a spreadsheet app, then save it as CSV again."
  end

  # Comma by default; semicolon or tab when the header line clearly uses
  # those (Excel in many European locales saves CSVs with semicolons).
  def self.sniff_separator(text)
    header = text.each_line.first.to_s
    [ ",", ";", "\t" ].max_by { |sep| header.count(sep) }.then { |sep| header.count(sep).zero? ? "," : sep }
  end

  def self.read_xlsx(data)
    Tempfile.create([ "chore_import", ".xlsx" ], binmode: true) do |file|
      file.write(data)
      file.flush
      guard_unzipped_size!(file.path)

      sheet = Roo::Excelx.new(file.path, file_warning: :ignore).sheet(0)
      sheet.first_row ? (sheet.first_row..sheet.last_row).map { |n| sheet.row(n) } : []
    end
  rescue Error
    raise
  rescue StandardError => e
    Rails.logger.info "ChoreSheet: couldn't read an .xlsx (#{e.class}: #{e.message})"
    raise Error, "That Excel file couldn't be read. Check it opens in Excel, then save it as .xlsx again."
  end

  def self.guard_unzipped_size!(path)
    Zip::File.open(path) do |zip|
      raise Error, "That Excel file is too large to import." if zip.sum(&:size) > MAX_XLSX_UNZIPPED
    end
  end

  private_class_method :text?, :utf8, :read_csv, :sniff_separator, :read_xlsx, :guard_unzipped_size!
end
