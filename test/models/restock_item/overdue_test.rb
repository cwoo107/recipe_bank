require "test_helper"

class RestockItem::OverdueTest < ActiveSupport::TestCase
  def item(name, days_ago, household: households(:one), list: restock_categories(:kitchen_one), **attributes)
    household.restock_items.create!(user: users(:one), name:, restock_category: list,
                                    last_restocked: days_ago && Date.current - days_ago, **attributes)
  end

  def names
    RestockItem::Overdue.new(households(:one)).periods.to_h { |period| [ period.days, period.items.map(&:name) ] }
  end

  test "each item is in one period, oldest first" do
    [ 29, 30, 59, 60, 89, 90, 400 ].each { |days| item("#{days} days", days) }

    assert_equal({ 30 => [ "59 days", "30 days" ], 60 => [ "89 days", "60 days" ], 90 => [ "400 days", "90 days" ] }, names)
  end

  test "never-bought items and other households' are left out" do
    item("Never", nil)
    item("Theirs", 45, household: households(:two), list: restock_categories(:pantry_two))

    assert_equal({ 30 => [], 60 => [], 90 => [] }, names)
    assert RestockItem::Overdue.new(households(:one)).empty?
  end

  test "an item marked Restock in an earlier week and never bought is included" do
    item("On the list", 150, restock: true, last_date_checked_restocked: 2.weeks.ago)

    assert_equal [ "On the list" ], names[90]
  end

  test "an item checked in this week, either way, is left out until the next week" do
    { mark_stocked!: "Dish soap", mark_restock!: "Foil" }.each do |check_in, name|
      checked = item(name, 70)
      assert_includes names[60], name

      checked.public_send(check_in)
      assert_not_includes names.values.flatten, name
      assert_equal Date.current - 70, checked.reload.last_restocked

      travel_to Date.current.next_week.noon do
        assert_includes names.values.flatten, name
      end
    end
  end

  test "a date in the previous calendar year" do
    travel_to Time.zone.local(2027, 1, 1, 9) do
      soap = item("Dish soap", nil)
      soap.update!(last_restocked: Date.new(2026, 8, 1))

      assert_equal 153, soap.days_since_restocked
      assert_equal [ "Dish soap" ], names[90]
    end
  end

  test "days are the household's, not UTC's" do
    Time.use_zone("Pacific/Honolulu") do
      # 8pm on Dec 1 in Honolulu is already Dec 2 in UTC.
      travel_to Time.zone.local(2026, 12, 1, 20) do
        item("29 days", 29)
        item("30 days", 30)
        assert_equal Date.new(2026, 11, 1), RestockItem.find_by(name: "30 days").last_restocked
        assert_equal [ "30 days" ], names[30]
      end
    end
  end
end
