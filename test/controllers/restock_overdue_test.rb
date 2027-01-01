require "test_helper"

# The "Not restocked in a while" section on the restock checklist.
class RestockOverdueTest < ActionDispatch::IntegrationTest
  setup do
    @kitchen = restock_categories(:kitchen_one)
    sign_in users(:one) # alice, household :one's owner
  end

  def item(name, days_ago, list: @kitchen)
    households(:one).restock_items.create!(user: users(:one), name:, restock_category: list, last_restocked: Date.current - days_ago)
  end

  # The section as the last Turbo Stream response re-rendered it.
  def streamed_section
    template = css_select("turbo-stream[action=replace][target=restock_overdue] template").first
    Nokogiri::HTML.fragment(template.inner_html).at("#restock_overdue")
  end

  test "three columns of items with their list and when they were last restocked" do
    item("Sponges", 29)
    soap = item("Dish soap", 45)
    item("Shampoo", 70, list: restock_categories(:bathrooms_one))
    item("Foil", 120)

    get restock_items_url

    assert_select "#restock_overdue:not(.hidden) h2", text: "Not restocked in a while"
    assert_select "#restock_overdue li", count: 3
    { 30 => [ "Dish soap", "Kitchen", 45 ], 60 => [ "Shampoo", "Bathrooms", 70 ], 90 => [ "Foil", "Kitchen", 120 ] }.each do |days, (name, list, ago)|
      assert_select "#restock_overdue_#{days}" do
        assert_select "h3", text: /\A#{days}\+ days\s+1\z/
        assert_select "li", count: 1
        assert_select "li p", text: name
        assert_select "li p", text: "List: #{list}"
        assert_select "li p", text: "Last restocked #{ago} days ago"
      end
    end
    assert_select "#restock_overdue_30 form[action=?] button", mark_stocked_restock_item_path(soap), text: "Stocked"
    assert_select "#restock_overdue_30 form[action=?] button", mark_restock_restock_item_path(soap), text: "Restock"
  end

  test "hidden when there's nothing to show, and absent while narrowed to stale items" do
    get restock_items_url
    assert_select "#restock_overdue.hidden", count: 1

    item("Foil", 120)
    get restock_items_url(stale: 1)
    assert_select "#restock_overdue", count: 0
    assert_select "#restock_stale_summary[data-filtered]"
  end

  test "Restock takes the item out, puts it on the shopping list and updates its card" do
    foil = item("Foil", 120)
    item("Dish soap", 45)

    patch mark_restock_restock_item_url(foil), as: :turbo_stream

    assert foil.reload.restock?
    assert_equal [ "Dish soap" ], streamed_section.css("li p:first-child").map(&:text)
    assert_select "turbo-stream[action=replace][target=restock_item_#{foil.id}]"
    assert_select "turbo-stream[action=replace][targets='#restock_stale_summary:not([data-filtered])']", text: /been restocked/, count: 0
  end

  test "Stocked takes the item out, keeps its last restocked date and updates its card" do
    soap = item("Dish soap", 45)

    patch mark_stocked_restock_item_url(soap), as: :turbo_stream

    assert soap.reload.stocked?
    assert_equal Date.current - 45, soap.last_restocked
    assert_includes streamed_section["class"], "hidden"
    assert_select "turbo-stream[action=replace][target=restock_item_#{soap.id}]"

    get restock_items_url
    assert_select "#restock_overdue li", count: 0
  end

  test "editing or deleting an item, or renaming or deleting its list, updates the section" do
    soap = item("Dish soap", 45)
    item("Foil", 46)

    patch restock_item_url(soap), params: { restock_item: { last_restocked: Date.current - 95 } }, as: :turbo_stream
    assert_equal "Dish soap", streamed_section.at("#restock_overdue_90 li p").text

    patch restock_category_url(@kitchen), params: { restock_category: { name: "Galley" } }, as: :turbo_stream
    assert_includes streamed_section.text, "List: Galley"

    delete restock_item_url(soap), as: :turbo_stream
    assert_select "turbo-stream[action=remove][target=restock_item_#{soap.id}]"
    assert_equal 1, streamed_section.css("li").size

    delete restock_category_url(@kitchen), as: :turbo_stream
    assert_empty streamed_section.css("li")
  end

  test "an item marked Restock in an earlier week shows with its badge and both buttons" do
    foil = item("Foil", 150)
    foil.update!(restock: true, last_date_checked_restocked: 2.weeks.ago)
    item("Dish soap", 150)

    get restock_items_url

    row = css_select("#restock_overdue_90 li").find { |li| li.text.include?("Foil") }
    assert_equal [ "Restock" ], row.css("span").map(&:text)
    assert_equal [ "Stocked", "Restock" ], row.css("button").map { |button| button.text.strip }
    assert_select "#restock_overdue_90 li span", count: 1
    assert_select "#restock_item_#{foil.id}", text: /Last restocked 150 days ago/

    patch mark_restock_restock_item_url(foil), as: :turbo_stream
    assert_equal [ "Dish soap" ], streamed_section.css("li p:first-child").map(&:text)
  end

  test "the 90+ days line and its filtered view are the 90+ column's items" do
    item("Foil", 150).update!(restock: true, last_date_checked_restocked: 2.weeks.ago)
    item("Dish soap", 90)
    item("Sponges", 89)
    item("Bleach", 120).mark_stocked!
    item("Napkins", 120).mark_restock!

    get restock_items_url
    assert_select "#restock_overdue_90 li", count: 2
    assert_select "#restock_stale_summary a", text: /2 items haven't been restocked in 90\+ days/

    get restock_items_url(stale: 1)
    assert_equal [ "Dish soap", "Foil" ], css_select("[id^=restock_item_] p.font-semibold").map(&:text).sort
  end

  test "days are counted in the household's time zone" do
    households(:one).update!(time_zone: "Hawaii")
    # 8pm on Dec 31 in Honolulu is already Jan 1 in UTC.
    travel_to Time.utc(2027, 1, 1, 6) do
      today = Date.new(2026, 12, 31)
      dates = [ 29, 30, 59, 60, 89, 90 ].map { |days| today - days } + [ Date.new(2026, 8, 1) ]
      dates.each { |date| item(date.iso8601, 0).update!(last_restocked: date) }

      get restock_items_url

      { 30 => [ 59, 30 ], 60 => [ 89, 60 ], 90 => [ 152, 90 ] }.each do |period, days|
        assert_equal days.map { |ago| "Last restocked #{ago} days ago" },
                     css_select("#restock_overdue_#{period} li p:last-of-type").map(&:text)
      end
    end
  end

  test "a limited member sees the items without the buttons" do
    soap = item("Dish soap", 45)
    sign_in users(:two) # bob, a limited member of household :one

    get restock_items_url
    assert_select "#restock_overdue li", count: 1
    assert_select "#restock_overdue form", count: 0

    patch mark_restock_restock_item_url(soap), as: :turbo_stream
    assert_not soap.reload.restock?
  end

  test "the section doesn't query per item" do
    count_queries = lambda do
      queries = 0
      callback = ->(*, payload) { queries += 1 if payload[:sql].match?(/FROM "restock_(items|categories)"/) && !payload[:cached] }
      ActiveSupport::Notifications.subscribed(callback, "sql.active_record") { get restock_items_url }
      queries
    end

    item("Item", 45)
    with_one = count_queries.call
    [ 46, 70, 71, 120 ].each { |days| item("Item #{days}", days) }

    assert_equal with_one, count_queries.call
    assert_select "#restock_overdue li", count: 5
  end
end
