require "test_helper"

class RestockItemTest < ActiveSupport::TestCase
  test "position is scoped to the list, shared across household members" do
    household = households(:one)
    category  = restock_categories(:kitchen_one)
    alice = users(:one)
    bob = users(:two) # also in household :one

    first = household.restock_items.create!(user: alice, name: "First", restock_category: category)
    second = household.restock_items.create!(user: bob, name: "Second", restock_category: category)

    assert_equal 1, first.reload.position
    assert_equal 2, second.reload.position
  end

  test "move_to_list! moves the item into the new list at the given position" do
    household = households(:one)
    item = household.restock_items.create!(user: users(:one), name: "Paper towels", restock_category: restock_categories(:kitchen_one))

    item.move_to_list!(restock_categories(:bathrooms_one).id, 1)

    assert_equal restock_categories(:bathrooms_one), item.restock_category
    assert_equal 1, item.position
  end

  test "requires a name" do
    item = RestockItem.new(household: households(:one), user: users(:one), restock_category: restock_categories(:kitchen_one))
    assert_not item.valid?
    assert_includes item.errors[:name], "can't be blank"
  end

  test "mark_stocked! sets stocked, clears restock, and stamps the check date" do
    item = restock_items(:one)
    item.update!(restock: true)

    item.mark_stocked!

    assert item.stocked?
    assert_not item.restock?
    assert_equal Date.current, item.last_date_checked_stocked.to_date
    assert item.stocked_badge?
    assert_not item.restock_badge?
  end

  test "mark_restock! sets restock, clears stocked, and stamps the check date" do
    item = restock_items(:one)
    item.update!(stocked: true)

    item.mark_restock!

    assert item.restock?
    assert_not item.stocked?
    assert_equal Date.current, item.last_date_checked_restocked.to_date
    assert item.restock_badge?
    assert_not item.stocked_badge?
  end

  test "a badge only shows while the check happened this week" do
    item = restock_items(:one)
    item.update!(stocked: true, last_date_checked_stocked: 2.weeks.ago)

    assert_not item.stocked_badge?
  end

  test "checked_this_week? is false until a check-in happens, then true" do
    item = restock_items(:one)
    assert_not item.checked_this_week?

    item.mark_stocked!
    assert item.checked_this_week?
  end

  test "checked_this_week? goes back to false once the check-in is stale" do
    item = restock_items(:one)
    item.update!(stocked: true, last_date_checked_stocked: 2.weeks.ago)

    assert_not item.checked_this_week?
  end

  test "only a restock (bought off the shopping list) dates last_restocked" do
    item = households(:one).restock_items.create!(user: users(:one), name: "Dish soap", restock_category: restock_categories(:kitchen_one))

    item.mark_restock!
    item.mark_stocked!
    assert_nil item.last_restocked, "check-ins on the card don't"

    item.mark_restock!
    item.mark_stocked!(restocked: true)
    assert_equal Date.current, item.last_restocked

    item.mark_restock!
    assert_equal Date.current, item.reload.last_restocked, "marking it Restock again keeps the date"
  end

  # ── Stale: last bought (last_restocked) STALE_AFTER or more ago ──

  def stale_item(**attributes)
    households(:one).restock_items.create!(user: users(:one), name: "Coffee", restock_category: restock_categories(:kitchen_one),
                                           stocked: true, **attributes)
  end

  def assert_stale(item, expected = true)
    item.reload
    assert_equal expected, item.stale?, "stale? for #{item.attributes.slice('stocked', 'restock', 'last_restocked', 'last_date_checked_stocked', 'created_at')}"  end

  def assert_not_stale(item) = assert_stale(item, false)

  test "an item bought 90 or more days ago is stale; 89 days ago is not" do
    assert_stale     stale_item(last_restocked: Date.current - 90, created_at: 1.year.ago)
    assert_stale     stale_item(last_restocked: Date.current - 200, created_at: 1.year.ago)
    assert_not_stale stale_item(last_restocked: Date.current - 89, created_at: 1.year.ago)
  end

  test "an item never bought is never stale, however old it or its last check-in" do
    assert_not_stale stale_item(stocked: false)
    assert_not_stale stale_item(stocked: false, created_at: 2.years.ago)
    assert_not_stale stale_item(last_date_checked_stocked: 1.year.ago, created_at: 2.years.ago)
    assert_not_stale stale_item(last_date_checked_stocked: 3.days.ago, created_at: 2.years.ago)
  end

  test "a recent check-in doesn't clear it" do
    assert_stale stale_item(last_restocked: Date.current - 200, last_date_checked_stocked: 3.days.ago, created_at: 1.year.ago)
    assert_stale stale_item(last_restocked: Date.current - 90, last_date_checked_stocked: Time.current, created_at: 1.year.ago)
  end

  test "an item marked Restock isn't stale that week, but is again in later weeks" do
    marked = { stocked: false, restock: true, last_restocked: Date.current - 365, created_at: 2.years.ago }
    assert_not_stale stale_item(**marked, last_date_checked_restocked: Time.current)
    assert_stale     stale_item(**marked, last_date_checked_restocked: 2.weeks.ago)
  end

  test "ticking it off the shopping list or marking it Restock clears it; checking it in doesn't" do
    checked = stale_item(last_restocked: Date.current - 365, created_at: 2.years.ago)
    checked.mark_stocked!
    assert_stale checked

    bought = stale_item(last_restocked: Date.current - 365, created_at: 2.years.ago)
    bought.mark_stocked!(restocked: true)
    assert_not_stale bought

    restocked = stale_item(last_restocked: Date.current - 365, created_at: 2.years.ago)
    restocked.mark_restock!
    assert_not_stale restocked
  end

  test "days are the household's, not UTC's" do
    Time.use_zone("Pacific/Honolulu") do
      # 8pm on Dec 1 in Honolulu is already Dec 2 in UTC.
      travel_to Time.zone.local(2026, 12, 1, 20) do
        assert_stale     stale_item(last_restocked: Date.new(2026, 9, 2), created_at: 1.year.ago)
        assert_not_stale stale_item(last_restocked: Date.new(2026, 9, 3), created_at: 1.year.ago)
        assert_equal 90, stale_item(last_restocked: Date.new(2026, 9, 2)).days_since_restocked
      end
    end
  end

  test "status_badge: a stale item's flag takes the place of Needs Check, not of Stocked" do
    assert_equal :stale,       stale_item(stocked: false, last_restocked: Date.current - 120).status_badge
    assert_equal :stale,       stale_item(last_restocked: Date.current - 120, last_date_checked_stocked: 2.weeks.ago).status_badge
    assert_equal :stocked,     stale_item(last_restocked: Date.current - 120, last_date_checked_stocked: Time.current).status_badge
    assert_equal :needs_check, stale_item(stocked: false, last_restocked: Date.current - 89).status_badge
    assert_equal :needs_check, stale_item(stocked: false).status_badge
    assert_equal :stocked,     stale_item(last_date_checked_stocked: Time.current).status_badge
    assert_equal :restock,     stale_item(stocked: false, restock: true, last_date_checked_restocked: Time.current).status_badge
  end

  test "days_since_restocked counts whole days since the purchase date, nil without one" do
    assert_equal 120, stale_item(last_restocked: Date.current - 120).days_since_restocked
    assert_equal 0, stale_item(last_restocked: Date.current).days_since_restocked
    assert_nil stale_item(last_date_checked_stocked: 95.days.ago).days_since_restocked
  end
end
