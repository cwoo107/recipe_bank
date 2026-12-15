# Screenshots for the marketing pages (app/assets/images/marketing), taken
# from a made-up household so no real family's data ends up on the site.
#
#   bin/rails marketing:demo_household   # once — builds "The Parkers" in the dev database
#   bin/rails marketing:screenshots      # headless Chrome → PNG + WebP, light and dark
#
# ONLY=chores,chores-mobile reshoots just those; THEME=dark just one theme.
#
# The demo household is left in place; RESET=1 on demo_household deletes it
# (and only it) and builds it fresh, in development only.
#
# The app stores' screenshots are taken from the live site
# (config/initializers/ruby_native.rb), so it can be built there too, once:
#
#   LIVE=1 bin/rails marketing:demo_household   # asks for the account's password
namespace :marketing do
  desc "Build the made-up household the marketing screenshots are taken from"
  task demo_household: :environment do
    live = Rails.env.production? && ENV["LIVE"] == "1"
    abort "Development only (or LIVE=1 in production)." unless Rails.env.development? || live

    if (existing = User.find_by(email: MarketingDemo::EMAIL))
      abort "The demo household already exists." if live
      abort "The demo household already exists. RESET=1 deletes it and builds it again." unless ENV["RESET"] == "1"

      existing.destroy!
      puts "Deleted the old demo household."
    end

    if live
      require "io/console"
      password = IO.console.getpass("Choose a password for #{MarketingDemo::EMAIL}: ")
      MarketingDemo.build!(password:)
    else
      MarketingDemo.build!
    end
    puts "Built the demo household (#{MarketingDemo::EMAIL})."
  end

  desc "Screenshot the demo household's pages for the marketing site"
  task screenshots: :environment do
    abort "Development only." unless Rails.env.development?

    user = User.find_by(email: MarketingDemo::EMAIL) or abort "Run bin/rails marketing:demo_household first."
    MarketingScreenshots.new(user).run
  end
end

class MarketingScreenshots
  OUTPUT = Rails.root.join("app/assets/images/marketing")
  WIDTH  = 1300
  MAX_HEIGHT = 1700 # CSS pixels — a long page is cut off here

  # Phone-sized versions ("<name>-mobile"), shown to visitors on phones.
  MOBILE = { width: 390, max_height: 844, scale: 3 } # an iPhone's screen
  MOBILE_PAGES = %w[meal-planning chores calendar plan-week].freeze

  # Theme → file name suffix ("<name>-dark"). THEME=dark shoots just one.
  THEMES = { "light" => "", "dark" => "-dark" }.freeze

  # Image name → the page it's taken from.
  def pages(week)
    {
      "meal-planning" => "/meals",
      "grocery-list"  => "/grocery_list",
      "todo-list"     => "/todos",
      "calendar"      => "/calendar/week",
      "chores"        => "/weekly_chores",
      "restock"       => "/restock_items",
      "plan-week"     => "/plan-week/todos?week=#{week}",
      "recipe-detail" => "/recipes/#{@user.recipes.find_by(title: 'Chicken Fajitas')&.id || @user.recipes.first.id}"
    }
  end

  def initialize(user)
    @user = user
  end

  def run
    require "capybara"
    require "selenium-webdriver"

    Capybara.register_driver(:marketing_chrome) do |app|
      options = Selenium::WebDriver::Chrome::Options.new
      options.add_argument("--headless=new")
      # Taller than any shot, so nothing has to resize (and redraw) mid-capture.
      options.add_argument("--window-size=#{WIDTH},#{MAX_HEIGHT + 200}")
      options.add_argument("--force-device-scale-factor=2")
      options.add_argument("--hide-scrollbars")
      options.add_argument("--force-prefers-reduced-motion")
      Capybara::Selenium::Driver.new(app, browser: :chrome, options:)
    end
    Capybara.server = :puma, { Silent: true }
    Capybara.app = Rails.application
    session = Capybara::Session.new(:marketing_chrome, Rails.application)

    # Sign in through the form, with a throwaway password made for this run.
    password = SecureRandom.base58(24)
    @user.update!(password:)
    session.visit "/users/sign_in"
    session.fill_in "Email", with: @user.email
    session.fill_in "Password", with: password
    session.find("input[type=submit][value='Sign in']").click
    session.assert_no_current_path("/users/sign_in")

    household = @user.household
    week = Date.current.beginning_of_week(household.week_start_symbol)

    # The grocery list comes from the meal plan — generate it the way a
    # person would, from its button.
    if household.grocery_lists.where(week_of: week...(week + 7)).none?
      session.visit "/grocery_list"
      session.click_on "Auto generate list"
      session.find("[data-action='click->turbo-confirm#accept']").click
      session.assert_no_text("Subtotal\n$0.00", wait: 10)
      sleep 1
    end

    only = ENV["ONLY"].to_s.split(",")
    themes = ENV["THEME"].present? ? THEMES.slice(*ENV["THEME"].split(",")) : THEMES
    original_theme = @user.theme
    browser = session.driver.browser

    # Each theme in turn — the marketing pages show the dark set to visitors
    # viewing them in dark mode (MarketingHelper#marketing_screenshot).
    themes.each do |theme, suffix|
      @theme = theme
      @user.update_column(:theme, theme)

      browser.execute_cdp("Emulation.clearDeviceMetricsOverride")
      browser.execute_cdp("Emulation.setTouchEmulationEnabled", enabled: false)
      pages(week).each do |name, path|
        next if only.any? && !only.include?(name)

        shoot(session, "#{name}#{suffix}", path)
      end

      # Then on a phone: Chrome's mobile emulation, so the pages lay out (and
      # their media queries match) as on one.
      browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: MOBILE[:width], height: MOBILE[:max_height] + 200,
                                                                deviceScaleFactor: MOBILE[:scale], mobile: true)
      browser.execute_cdp("Emulation.setTouchEmulationEnabled", enabled: true)
      pages(week).slice(*MOBILE_PAGES).each do |name, path|
        next if only.any? && !only.include?("#{name}-mobile")

        # A week of calendar is too cramped on a phone — show its busiest day,
        # from an hour before its first event.
        if name == "calendar"
          day, first_hour = busiest_day(household, week)
          path = "/calendar/day?date=#{day}"
          @scroll_to_hour = [ first_hour - 1, 0 ].max
        end
        shoot(session, "#{name}-mobile#{suffix}", path, max_height: MOBILE[:max_height])
      end
    end
  ensure
    @user.update_column(:theme, original_theme) if original_theme
    session&.driver&.quit
  end

  private

  # The day (in the household's zone) with the most timed events, and the
  # hour its first one starts.
  def busiest_day(household, week)
    Time.use_zone(household.time_zone.presence || Time.zone) do
      day, events = household.calendar_events.where(all_day: false)
                             .where(starts_at: week.in_time_zone...(week + 7).in_time_zone)
                             .group_by { |event| event.starts_at.in_time_zone.to_date }
                             .max_by { |_day, day_events| day_events.size }
      day ? [ day, events.map { |event| event.starts_at.in_time_zone.hour }.min ] : [ week, 9 ]
    end
  end

  def shoot(session, name, path, max_height: MAX_HEIGHT)
    session.visit path
    sleep 1 # Stimulus settles

    # Just the page itself: no navbar, banners or planning bar.
    session.execute_script(<<~JS)
      document.querySelectorAll("body > nav, body > header, #trial_banner, [id^=plan_week_bar], #flash, .fixed").forEach(el => el.style.display = "none")
      document.documentElement.style.colorScheme = "#{@theme}"
    JS
    sleep 2 # charts animate in

    # The calendar opens on early morning; show the busy afternoon and evening
    # (or, for the day view, from the hour set for it).
    fraction = name.start_with?("calendar-mobile") ? @scroll_to_hour / 24.0 : 0.4
    session.execute_script(<<~JS) if name.start_with?("calendar")
      document.querySelectorAll("main *").forEach(el => {
        if (el.scrollHeight > el.clientHeight + 50 && getComputedStyle(el).overflowY.match(/auto|scroll/)) el.scrollTop = el.scrollHeight * #{fraction}
      })
    JS
    sleep 0.5

    # Through Chrome's DevTools, clipped to the page's content (and no
    # further down than max_height, which the window is tall enough for).
    rect = session.evaluate_script(<<~JS)
      (() => { const r = document.querySelector("main").getBoundingClientRect()
               return { x: r.left + window.scrollX, y: r.top + window.scrollY, width: r.width, height: r.height } })()
    JS
    shot = session.driver.browser.execute_cdp("Page.captureScreenshot", format: "png", captureBeyondViewport: false,
                                              clip: { x: rect["x"], y: rect["y"], width: rect["width"],
                                                      height: [ rect["height"], max_height ].min, scale: 1 })
    png = OUTPUT.join("#{name}.png")
    File.binwrite(png, Base64.decode64(shot["data"]))
    system("cwebp", "-quiet", "-q", "82", png.to_s, "-o", OUTPUT.join("#{name}.webp").to_s, exception: true)
    puts "#{name}: #{png}"
  end
end
