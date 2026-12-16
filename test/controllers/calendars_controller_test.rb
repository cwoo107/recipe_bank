require "test_helper"

class CalendarsControllerTest < ActionDispatch::IntegrationTest
  # test "the truth" do
  #   assert true
  # end

  test "every view has a key naming the calendars that are showing" do
    sign_in users(:one)
    shown  = calendar_sources(:one)
    hidden = shown.dup.tap { |source| source.update!(name: "Old soccer schedule", color: "honey", visible: false, ical_url: "https://example.com/soccer.ics") }

    [ day_calendars_path, week_calendars_path, month_calendars_path(year: 2026, month: 12) ].each do |path|
      get path

      assert_select "#calendar_source_key", 1 do
        assert_select "span", text: shown.name
        assert_select "span.bg-olive-500", 1
        assert_select "span", text: hidden.name, count: 0
      end
    end
  end

  test "no key when no calendars are showing" do
    sign_in users(:one)
    households(:one).calendar_sources.update_all(visible: false)
    get day_calendars_path

    assert_select "#calendar_source_key", 0
  end
end
