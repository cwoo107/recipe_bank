# A Google Sheets link pasted into the chore import, read as CSV. There's no
# Sheets API here (that would need another OAuth scope and Google's
# verification), so the sheet has to be shared as "Anyone with the link can
# view" — then Google hands out its CSV export to anyone, us included.
#
#   GoogleSheetLink.new("https://docs.google.com/spreadsheets/d/abc/edit#gid=0").fetch # => CSV text
#
# Only docs.google.com spreadsheet links are accepted, and the fetch goes
# through SafeUrlFetcher like every other user-supplied URL.
class GoogleSheetLink
  class Error < StandardError; end

  HOST = "docs.google.com".freeze

  # /spreadsheets/d/<id>/edit, /view, /export…, and the "Publish to the web"
  # form /spreadsheets/d/e/<id>/pubhtml.
  PATH      = %r{\A/spreadsheets/d/(?<published>e/)?(?<id>[\w-]{10,})(?:/|\z)}
  GID       = /(?:\A|[#&?])gid=(?<gid>\d+)/

  NOT_A_SHEET = "That doesn't look like a Google Sheets link. Open the sheet in Google Sheets and copy the address from your browser.".freeze
  NOT_SHARED  = "We couldn't open that sheet — it isn't shared publicly. In Google Sheets, click Share, " \
                "set General access to \"Anyone with the link\" (Viewer), then paste the link again.".freeze

  def initialize(url)
    @url = url.to_s.strip
    @uri = URI.parse(@url) rescue nil
  end

  def valid?
    @uri.is_a?(URI::HTTPS) && @uri.host&.downcase == HOST && @uri.path.match?(PATH)
  end

  # The sheet's CSV export address — the tab the link pointed at (its gid),
  # or the first tab.
  def csv_export_url
    raise Error, NOT_A_SHEET unless valid?

    match = @uri.path.match(PATH)
    gid   = [ @uri.fragment, @uri.query ].compact.filter_map { |part| part[GID, :gid] }.first
    if match[:published]
      "https://#{HOST}/spreadsheets/d/e/#{match[:id]}/pub?#{{ output: 'csv', gid: gid }.compact.to_query}"
    else
      "https://#{HOST}/spreadsheets/d/#{match[:id]}/export?#{{ format: 'csv', gid: gid }.compact.to_query}"
    end
  end

  # The sheet as CSV text. A sheet that isn't shared answers with Google's
  # sign-in page (HTML) rather than an error, so that's checked for too.
  def fetch(max_bytes:)
    body, = SafeUrlFetcher.new(csv_export_url, accept: "text/csv", max_bytes:).fetch
    raise Error, NOT_SHARED if html?(body)
    body
  rescue SafeUrlFetcher::Error => e
    raise Error, NOT_SHARED if [ 401, 403 ].include?(e.status)
    raise Error, "That sheet couldn't be found. Check the link, and that the sheet hasn't been deleted." if e.status == 404
    raise Error, "That sheet is too large to import." if e.reason == :too_large
    raise Error, e.message
  end

  private

  def html?(body)
    body.to_s.b.lstrip.first(200).downcase.match?(/\A(?:\xEF\xBB\xBF)?<(?:!doctype html|html|head)/n)
  end
end
