require "test_helper"
require_relative "../support/fake_network"

class GoogleSheetLinkTest < ActiveSupport::TestCase
  include FakeNetwork

  ID = "1AbCdEfGhIjKlMnOpQrStUvWxYz0123456789".freeze

  test "a sheet's link becomes its CSV export, keeping the tab" do
    {
      "https://docs.google.com/spreadsheets/d/#{ID}/edit#gid=123"         => "https://docs.google.com/spreadsheets/d/#{ID}/export?format=csv&gid=123",
      "https://docs.google.com/spreadsheets/d/#{ID}/edit?usp=sharing"     => "https://docs.google.com/spreadsheets/d/#{ID}/export?format=csv",
      "https://docs.google.com/spreadsheets/d/#{ID}"                      => "https://docs.google.com/spreadsheets/d/#{ID}/export?format=csv",
      " https://docs.google.com/spreadsheets/d/#{ID}/view?gid=7#gid=7 "   => "https://docs.google.com/spreadsheets/d/#{ID}/export?format=csv&gid=7",
      "https://docs.google.com/spreadsheets/d/e/2PACX-#{ID}/pubhtml"      => "https://docs.google.com/spreadsheets/d/e/2PACX-#{ID}/pub?output=csv"
    }.each do |url, export|
      assert_equal export, GoogleSheetLink.new(url).csv_export_url, url
    end
  end

  test "only docs.google.com spreadsheet links are accepted" do
    [ "http://docs.google.com/spreadsheets/d/#{ID}/edit", "https://docs.google.com.evil.example/spreadsheets/d/#{ID}",
      "https://docs.google.com/document/d/#{ID}/edit", "https://drive.google.com/file/d/#{ID}", "file:///etc/passwd", "nonsense", "" ].each do |url|
      assert_not GoogleSheetLink.new(url).valid?, url
      assert_raises(GoogleSheetLink::Error) { GoogleSheetLink.new(url).csv_export_url }
    end
  end

  test "a shared sheet is fetched as CSV through SafeUrlFetcher" do
    with_fake_network(http_response(307, location: "https://doc-0s.googleusercontent.com/export/abc"),
                      http_response(200, body: "Name\nSweep\n")) do |http|
      assert_equal "Name\nSweep\n", GoogleSheetLink.new("https://docs.google.com/spreadsheets/d/#{ID}/edit#gid=0").fetch(max_bytes: 1.megabyte)
      assert_equal "/spreadsheets/d/#{ID}/export?format=csv&gid=0", http.requests.first.path
    end
  end

  test "a sheet that isn't shared says how to share it" do
    with_fake_network(http_response(200, body: file_fixture("google_sheet_not_shared.html").read)) do
      error = assert_raises(GoogleSheetLink::Error) { GoogleSheetLink.new("https://docs.google.com/spreadsheets/d/#{ID}/edit").fetch(max_bytes: 1.megabyte) }
      assert_equal GoogleSheetLink::NOT_SHARED, error.message
    end

    with_fake_network(http_response(401)) do
      error = assert_raises(GoogleSheetLink::Error) { GoogleSheetLink.new("https://docs.google.com/spreadsheets/d/#{ID}/edit").fetch(max_bytes: 1.megabyte) }
      assert_equal GoogleSheetLink::NOT_SHARED, error.message
    end
  end
end
