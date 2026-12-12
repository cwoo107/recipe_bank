require "test_helper"

class RestockItemsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @item = restock_items(:one) # belongs to household :one (alice + bob)
    @category = restock_categories(:bathrooms_one)
    sign_in users(:one) # alice
  end

  test "should get index" do
    get restock_items_url
    assert_response :success
  end

  test "should create restock item" do
    assert_difference("RestockItem.count") do
      post restock_items_url, params: { restock_item: { name: "Paper towels", restock_category_id: restock_categories(:kitchen_one).id } }
    end

    assert_equal households(:one), RestockItem.last.household
  end

  test "should update restock item" do
    patch restock_item_url(@item), params: { restock_item: { name: "Updated" } }
    assert_redirected_to restock_items_url
    assert_equal "Updated", @item.reload.name
  end

  test "should destroy restock item" do
    assert_difference("RestockItem.count", -1) do
      delete restock_item_url(@item)
    end
  end

  test "reorder updates positions within a list" do
    other = households(:one).restock_items.create!(user: users(:one), name: "Second", restock_category: @item.restock_category)

    post reorder_restock_items_url, params: { restock_category_id: @item.restock_category_id, order: [ other.id, @item.id ] }

    assert_equal 1, other.reload.position
    assert_equal 2, @item.reload.position
  end

  test "move relocates an item to a different list" do
    kitchen = restock_categories(:kitchen_one)
    post move_restock_item_url(@item), params: { restock_category_id: kitchen.id, position: 1 }

    assert_equal kitchen, @item.reload.restock_category
  end

  test "mark_stocked marks the item stocked" do
    patch mark_stocked_restock_item_url(@item)

    assert @item.reload.stocked?
    assert_not @item.restock?
  end

  test "mark_restock marks the item needing restock" do
    patch mark_restock_restock_item_url(@item)

    assert @item.reload.restock?
    assert_not @item.stocked?
  end

  test "an admin in the same household can see and edit the item" do
    household_members(:one).update!(role: :admin)
    sign_in users(:two) # bob, now an admin in household :one

    patch restock_item_url(@item), params: { restock_item: { name: "Bob edited this" } }
    assert_redirected_to restock_items_url
    assert_equal "Bob edited this", @item.reload.name
  end

  test "a user in a different household cannot edit the item" do
    sign_in users(:three) # carol, household :two

    patch restock_item_url(@item), params: { restock_item: { name: "Should not work" } }
    assert_response :not_found
  end

  test "the card shows when the item was last restocked, and the form can set it" do
    patch restock_item_url(@item), params: { restock_item: { last_restocked: "2025-09-14" } }
    assert_equal Date.new(2025, 9, 14), @item.reload.last_restocked

    get restock_items_url
    assert_select "#restock_item_#{@item.id}", text: /Last restocked Sep 14, 2025/
  end

  test "ticking an item off the shopping list dates last_restocked; the card's buttons don't" do
    patch mark_restock_restock_item_url(@item), as: :turbo_stream
    patch mark_stocked_restock_item_url(@item), as: :turbo_stream
    assert_nil @item.reload.last_restocked

    @item.update!(last_restocked: Date.new(2025, 9, 14))
    patch mark_restock_restock_item_url(@item), as: :turbo_stream
    patch mark_stocked_restock_item_url(@item), params: { context: "shopping" }, as: :turbo_stream
    assert_equal Date.current, @item.reload.last_restocked

    # Unticking it straight away puts back the date it replaced.
    assert_select "input[name=previous_restocked][value='2025-09-14']"
    patch mark_restock_restock_item_url(@item), params: { context: "shopping", previous_restocked: "2025-09-14" }, as: :turbo_stream
    assert_equal Date.new(2025, 9, 14), @item.reload.last_restocked
    assert @item.restock?
  end

  test "unticking a first-ever restock clears the date again" do
    @item.mark_restock!
    patch mark_stocked_restock_item_url(@item), params: { context: "shopping" }, as: :turbo_stream
    assert_select "input[name=previous_restocked][value='']"

    patch mark_restock_restock_item_url(@item), params: { context: "shopping", previous_restocked: "" }, as: :turbo_stream
    assert_nil @item.reload.last_restocked
  end

  test "adding an item clears the form it came from, keeping its list" do
    kitchen = restock_categories(:kitchen_one)

    post restock_items_url, params: { restock_item: { name: "Sponges", brand: "Scotch-Brite", restock_category_id: kitchen.id } },
                            headers: { "Turbo-Frame" => "new_restock_item_#{kitchen.id}" }, as: :turbo_stream

    assert_match %(<turbo-stream action="prepend" target="restock_items_#{kitchen.id}">), response.body
    assert_select "turbo-stream[action=replace][target=new_restock_item_#{kitchen.id}]" do
      assert_select "template" do |template|
        form = Nokogiri::HTML.fragment(template.first.inner_html)
        assert_equal "", form.at("input[name='restock_item[name]']")["value"].to_s
        assert_nil form.at("input[name='restock_item[brand]']")["value"]
        assert_equal kitchen.id.to_s, form.at("select[name='restock_item[restock_category_id]'] option[selected]")["value"]
      end
    end
  end

  # ── Stale flag: not restocked (bought) for RestockItem::STALE_AFTER ──

  def make_stale(item, last_restocked: 4.months.ago.to_date)
    item.update!(stocked: true, restock: false, last_restocked:, created_at: 1.year.ago)
    item
  end

  test "the checklist flags stale items only, with a summary linking to them" do
    make_stale(@item)
    never = make_stale(households(:one).restock_items.create!(user: users(:one), name: "Rice", restock_category: restock_categories(:kitchen_one)),
                       last_restocked: nil)
    checked = make_stale(households(:one).restock_items.create!(user: users(:one), name: "Flour", restock_category: restock_categories(:kitchen_one)),
                         last_restocked: nil)
    checked.update!(last_date_checked_stocked: 1.year.ago)
    rechecked = make_stale(households(:one).restock_items.create!(user: users(:one), name: "Sugar", restock_category: restock_categories(:kitchen_one)))
    rechecked.update!(last_date_checked_stocked: 2.days.ago)
    fresh = households(:one).restock_items.create!(user: users(:one), name: "Salt", restock_category: restock_categories(:kitchen_one),
                                                   stocked: true, last_restocked: Date.current, created_at: 1.year.ago)

    get restock_items_url

    bought = 4.months.ago.to_date
    days = (Date.current - bought).to_i
    assert_select "#restock_item_#{@item.id} span[title=?]", "Last restocked #{bought.strftime(bought.year == Date.current.year ? '%b %-d' : '%b %-d, %Y')}",
                  text: "Last restocked #{days} days ago"
    assert_select "#restock_item_#{rechecked.id} span", text: "Last restocked #{days} days ago"
    assert_select "#restock_item_#{never.id}", text: /days ago/, count: 0
    assert_select "#restock_item_#{checked.id}", text: /days ago/, count: 0
    assert_select "span", text: /Last checked|Not checked in/, count: 0
    assert_select "#restock_item_#{@item.id}", text: /Check:|not restocked yet/, count: 0
    assert_select "#restock_item_#{fresh.id}", text: /days ago/, count: 0
    assert_select "#restock_stale_summary a[href=?]", restock_items_path(stale: 1),
                  text: /2 items haven't been restocked in 90\+ days/
  end

  test "a stale item's flag stands in for Needs Check; Stocked keeps its badge beside it" do
    make_stale(@item)
    @item.update!(stocked: false)
    plain = households(:one).restock_items.create!(user: users(:one), name: "Rice", restock_category: restock_categories(:kitchen_one))
    stocked = make_stale(households(:one).restock_items.create!(user: users(:one), name: "Flour", restock_category: restock_categories(:kitchen_one)))
    stocked.update!(last_date_checked_stocked: Time.current)

    get restock_items_url

    assert_select "#restock_item_#{@item.id}", text: /Last restocked \d+ days ago/
    assert_select "#restock_item_#{@item.id}", text: /Needs Check/, count: 0
    assert_select "#restock_item_#{plain.id}", text: /Needs Check/
    assert_select "#restock_item_#{stocked.id} span", text: "Stocked"
    assert_select "#restock_item_#{stocked.id}", text: /Last restocked \d+ days ago/
    assert_select "#restock_item_#{stocked.id}", text: /Needs Check/, count: 0
  end

  test "once the flag clears, the card's normal badge comes back" do
    make_stale(@item)
    @item.update!(stocked: false)
    @item.update!(last_restocked: Date.current - 10)

    get restock_items_url

    assert_select "#restock_item_#{@item.id}", text: /Needs Check/
    assert_select "#restock_item_#{@item.id}", text: /days ago/, count: 0
  end

  test "no summary when nothing is stale" do
    get restock_items_url

    assert_select "#restock_stale_summary", text: /restocked in/, count: 0
    assert_select "#restock_item_#{@item.id}", text: /days ago/, count: 0
  end

  test "the summary is singular for one item" do
    make_stale(@item)

    get restock_items_url

    assert_select "#restock_stale_summary a", text: /1 item hasn't been restocked in 90\+ days/
  end

  test "?stale=1 shows just the stale items, without drag-and-drop" do
    make_stale(@item)
    fresh = households(:one).restock_items.create!(user: users(:one), name: "Salt", restock_category: restock_categories(:kitchen_one))
    never = make_stale(households(:one).restock_items.create!(user: users(:one), name: "Rice", restock_category: restock_categories(:kitchen_one)),
                       last_restocked: nil)

    get restock_items_url(stale: 1)

    assert_select "#restock_item_#{@item.id}"
    assert_select "#restock_item_#{fresh.id}", count: 0
    assert_select "#restock_item_#{never.id}", count: 0
    assert_select "#restock_category_#{restock_categories(:kitchen_one).id}", count: 0
    assert_select "#restock_stale_summary", text: /Showing 1 item not restocked in 90\+ days\./
    assert_select "#restock_stale_summary a[href=?]", restock_items_path, text: "Show all items"
    assert_select "[data-controller=kanban]", count: 0
    assert_select "[data-controller=reorder]", count: 0
  end

  test "?stale=1 with nothing stale still offers the way back" do
    get restock_items_url(stale: 1)

    assert_select "#restock_stale_summary", text: /Showing 0 items/
    assert_select "#restock_stale_summary a[href=?]", restock_items_path
  end

  test "checking a stale item in keeps its flag in the re-rendered card" do
    make_stale(@item)
    days = (Date.current - 4.months.ago.to_date).to_i

    patch mark_stocked_restock_item_url(@item), as: :turbo_stream

    assert_select "turbo-stream[action=replace][target=restock_item_#{@item.id}]"
    assert_match "Last restocked #{days} days ago", response.body
    assert @item.reload.stale?
    assert_match(%r{<span[^>]*>\s*Stocked\s*</span>}, response.body)
    assert_no_match(/Needs Check/, response.body)
  end

  test "ticking a stale item off the shopping list clears its flag" do
    make_stale(@item)
    @item.update!(restock: true, stocked: false)

    patch mark_stocked_restock_item_url(@item, context: "shopping", date: Date.current.iso8601), as: :turbo_stream

    assert_response :success
    assert_equal Date.current, @item.reload.last_restocked
    assert_not @item.stale?
    assert_no_match(/Last restocked \d+ days? ago/, response.body)
  end

  test "marking a stale item Restock clears its flag in the re-rendered card" do
    make_stale(@item)

    patch mark_restock_restock_item_url(@item), as: :turbo_stream

    assert_select "turbo-stream[action=replace][target=restock_item_#{@item.id}]"
    assert_no_match(/Last restocked \d+ days? ago/, response.body)
    assert_match(%r{<span[^>]*>\s*Restock\s*</span>}, response.body)
    assert_not @item.reload.stale?
  end

  test "deciding staleness doesn't query per item" do
    count_queries = lambda do
      queries = 0
      callback = ->(*, payload) { queries += 1 if payload[:sql].include?(%("restock_items")) }
      ActiveSupport::Notifications.subscribed(callback, "sql.active_record") { get restock_items_url }
      queries
    end

    make_stale(@item)
    with_one = count_queries.call
    5.times { |i| make_stale(households(:one).restock_items.create!(user: users(:one), name: "Item #{i}", restock_category: @category)) }

    assert_equal with_one, count_queries.call
    assert_select "#restock_stale_summary", text: /6 items/
  end

  test "limited members see the flags but still can't act on them" do
    make_stale(@item)
    sign_in users(:two) # bob, a limited member of household :one

    get restock_items_url

    assert_select "#restock_item_#{@item.id}", text: /Last restocked \d+ days ago/
    assert_select "#restock_item_#{@item.id} form", count: 0
    assert_select "#restock_stale_summary a[href=?]", restock_items_path(stale: 1)
  end
end
