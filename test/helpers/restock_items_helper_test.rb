require "test_helper"

class RestockItemsHelperTest < ActionView::TestCase
  setup { travel_to Time.zone.local(2026, 12, 12, 10) }

  def item(**attributes)
    RestockItem.new(stocked: true, created_at: 2.years.ago, **attributes)
  end

  test "a purchase date reads as last restocked, in days" do
    stale = item(last_restocked: Date.new(2026, 8, 14))
    assert_equal "Last restocked 120 days ago", restock_stale_flag(stale)
    assert_equal "Last restocked Aug 14", restock_stale_flag_title(stale)
  end

  test "a more recent check-in doesn't change it" do
    stale = item(last_restocked: Date.new(2026, 8, 14), last_date_checked_stocked: Time.zone.local(2026, 12, 1, 9))
    assert_equal "Last restocked 120 days ago", restock_stale_flag(stale)
    assert_equal "Last restocked Aug 14", restock_stale_flag_title(stale)
  end

  test "the hover date carries the year when it isn't this year" do
    assert_equal "Last restocked Dec 1, 2025", restock_stale_flag_title(item(last_restocked: Date.new(2025, 12, 1)))
  end

  test "one day is singular" do
    assert_equal "Last restocked 1 day ago", restock_stale_flag(item(last_restocked: Date.new(2026, 12, 11)))
  end
end
