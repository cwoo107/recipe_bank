require "test_helper"

# The marketing pages' interactive parts: the feature pages' zooming
# screenshot, the loose cards and the home page's box of cards.
class MarketingPagesTest < ActionDispatch::IntegrationTest
  FEATURE_PAGES = { "meal-planning" => 3, "grocery-lists" => 3, "todos" => 3,
                    "calendar" => 3, "restock" => 3, "chores" => 6, "plan-your-week" => 6 }.freeze

  test "every point on a feature page has a spot on the screenshot to zoom to" do
    FEATURE_PAGES.each do |page, points|
      get "/features/#{page}"
      assert_response :success, page
      assert_select "[data-feature-tour-target=lens] img", { minimum: 1 }, page
      assert_select "[data-feature-tour-target=item]", { count: points }, page do |items|
        items.each do |item|
          x, _y, width = item["data-focus"].split.map(&:to_f)
          assert_operator x + width, :<=, 100, "#{page}: #{item['data-focus']}"
        end
      end
    end
  end

  # As lazy images they came up blank about half the time.
  test "the loose cards are backgrounds, light and dark" do
    get "/features/restock"
    assert_select "[data-loose-cards-target=card]", count: 4 do |cards|
      cards.each do |card|
        assert_select card, "img", count: 0
        assert_select card, "span.dark\\:hidden[style*=?]", "marketing/restock-", count: 1
        assert_select card, "span.hidden.dark\\:block[style*=?]", "marketing/restock-dark", count: 1
      end
    end
  end

  test "the loose cards are hidden from screen readers" do
    %w[/ /pricing /features/chores].each do |path|
      get path
      assert_select "[data-controller=loose-cards][aria-hidden=true] [data-loose-cards-target=card]", { minimum: 1 }, path
    end
  end

  test "the home page's box has a tab and a link for every feature" do
    get root_path
    assert_select "[data-card-box-target=card]", count: 8 do
      assert_select "h3 button", count: 8
      assert_select "a[href^='/features/']", count: 8
    end
  end
end
