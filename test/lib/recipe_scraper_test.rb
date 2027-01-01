require "test_helper"
require "minitest/mock"

class RecipeScraperTest < ActiveSupport::TestCase
  def scraper_for(html)
    scraper = RecipeScraper.new("https://example.com/r")
    scraper.instance_variable_set(:@doc, Nokogiri::HTML(html))
    scraper
  end

  def scrape_fixture(name)
    scraper_for(file_fixture(name).read).scrape_document
  end

  test "finds a Recipe nested in an @graph inside an array, with a list for its @type" do
    data = scrape_fixture("recipe_jsonld_graph.html")

    assert_equal "Mom’s Apple Pie", data[:title]
    assert_equal 8, data[:servings]
    assert_equal ["2 ½ cups flour", "6 apples"], data[:ingredients]
  end

  test "decodes entities and drops tags in JSON-LD text" do
    data = scrape_fixture("recipe_jsonld_graph.html")

    assert_equal "Flaky crust & tart apples.", data[:description]
    assert_equal ["Crust: Mix the flour.", "Chill it.", "Bake at 375°F."], data[:steps]
  end

  test "reads a page without recipe data from its HTML, using the meta description" do
    data = scrape_fixture("recipe_plain_html.html")

    assert_equal "Tomato Soup", data[:title]
    assert_equal "A simple weeknight soup.", data[:description]
    assert_equal 4, data[:servings]
    assert_equal ["1 can tomatoes", "Salt & pepper"], data[:ingredients]
    assert_equal ["Simmer the tomatoes.", "Season."], data[:steps]
  end

  def scrape_with_fetch_error(error)
    fetcher = Object.new
    fetcher.define_singleton_method(:fetch) { raise error }
    SafeUrlFetcher.stub(:new, fetcher) do
      assert_raises(SafeUrlFetcher::Error) { RecipeScraper.new("https://example.com/r").scrape }
    end
  end

  test "a site that blocks the fetch points to importing from a file" do
    blocked = SafeUrlFetcher::Error.new("The site responded with an error (403).", reason: :http_status, status: 403)
    error = scrape_with_fetch_error(blocked)

    assert_equal RecipeScraper::BLOCKED_MESSAGE, error.message
    assert_equal 403, error.status
  end

  test "other fetch errors keep their own message" do
    missing = SafeUrlFetcher::Error.new("The site responded with an error (404).", reason: :http_status, status: 404)

    assert_equal missing.message, scrape_with_fetch_error(missing).message
  end

  test "a page with no recipe comes back empty rather than with a placeholder title" do
    data = scrape_fixture("not_a_recipe.html")

    assert_nil data[:title]
    assert_empty data[:ingredients]
    assert_empty data[:steps]
  end

  def jsonld_page(**recipe)
    scraper_for(%(<script type="application/ld+json">#{{ "@type": "Recipe", name: "Soup", **recipe }.to_json}</script>))
  end

  test "blank ingredients and steps in JSON-LD don't count as found" do
    blank_lists = jsonld_page(recipeIngredient: [ "", " ", nil ], recipeInstructions: [ "", { text: " " } ]).scrape_document
    assert_equal [ "Soup", [], [] ], blank_lists.values_at(:title, :ingredients, :steps)

    blank_strings = jsonld_page(recipeIngredient: " ", recipeInstructions: " ").scrape_document
    assert_equal [ "Soup", [], [] ], blank_strings.values_at(:title, :ingredients, :steps)

    assert_equal [ "1 onion" ], jsonld_page(recipeIngredient: [ "", "1 onion" ]).scrape_document[:ingredients]
  end

  # The whole text is compared, so this also covers the chrome being left
  # out (the site's header but not the post's, which has its title; a form's
  # controls but not its label), source line breaks inside a paragraph, and
  # the empty paragraph.
  test "page text is the post, one line per block" do
    assert_equal <<~TEXT.chomp, scraper_for(file_fixture("recipe_blog_post.html").read).page_text
      Freezer Burritos
      We make these on repeat, and they keep us fed all week.
      Ingredients
      1 bell pepper, diced
      12–14 eggs
      Salt & pepper
      2 cups cottage cheese
      Instructions
      Preheat the oven to 350°F.
      Bake for 20 minutes.
      To reheat:
      Microwave for 1 minute.
      Get our newsletter
    TEXT
  end

  test "page text keeps a header inside <main>, as well as one inside an article" do
    page = "<body><header>Our Blog</header><main><header><h1>Onion Soup</h1></header><p>1 onion</p></main></body>"

    assert_equal "Onion Soup\n1 onion", scraper_for(page).page_text
  end

  test "a page wrapped in one form still has its text" do
    page = "<body><form><input value='x'><h1>Onion Soup</h1><p>1 onion</p><button>Search</button></form></body>"

    assert_equal "Onion Soup\n1 onion", scraper_for(page).page_text
  end

  test "page text keeps the line breaks of preformatted text" do
    assert_equal "1 egg\n2 cups flour", scraper_for("<body><pre>1 egg\n2 cups flour</pre></body>").page_text
  end

  test "reading the page text leaves the page as it was" do
    scraper = scraper_for(file_fixture("recipe_blog_post.html").read)
    html    = scraper.doc.to_html
    scraped = scraper.scrape_document

    scraper.page_text

    assert_equal html, scraper.doc.to_html
    assert_equal scraped, scraper.scrape_document
    assert_equal "Freezer Burritos", scraped[:title]
    assert_empty scraped[:ingredients]
  end

  test "page text stops at the cap" do
    text = scraper_for("<body>#{'<p>onion</p>' * RecipeScraper::MAX_PAGE_TEXT}</body>").page_text

    assert_equal RecipeScraper::MAX_PAGE_TEXT, text.length
    assert text.start_with?("onion\nonion\n")
  end

  test "page text is empty when there's no page or no body" do
    assert_equal "", RecipeScraper.new("https://example.com/r").page_text
    assert_equal "", scraper_for("").page_text
    assert_equal "", scraper_for("<html><head><title>Soup</title></head></html>").page_text
  end
end
