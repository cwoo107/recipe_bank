module MarketingHelper
  # Where refund requests and privacy questions go (Terms, Privacy, Refunds).
  SUPPORT_EMAIL = "support@thehomemakershaven.com".freeze

  # The app's own card colors, for the marketing pages' cards.
  MARKETING_TINTS = [
    "bg-seafoam-200 dark:bg-seafoam-900",
    "bg-honey-200 dark:bg-honey-900",
    "bg-mauve-200 dark:bg-mauve-800",
    "bg-sage-200 dark:bg-sage-800",
    "bg-terracotta-200 dark:bg-terracotta-900",
    "bg-mist-200 dark:bg-mist-800",
    "bg-dusty-rose-200 dark:bg-dusty-rose-900",
    "bg-taupe-200 dark:bg-taupe-800"
  ].freeze

  # Single cards cut out of the screenshots, to scatter around a page
  # (static_pages/_loose_cards): which screenshot, then left, top, width and
  # height in its pixels. The light and dark screenshots line up, so one set
  # of numbers does for both; check them again if the screenshots are retaken.
  SCREENSHOT_WIDTH = 2560
  SCREENSHOT_HEIGHTS = { "meal-planning" => 3400, "grocery-list" => 3400, "recipe-detail" => 3104, "todo-list" => 2486,
                         "calendar" => 1692, "restock" => 2644, "chores" => 2796, "plan-week" => 3400 }.freeze
  CUTOUTS = {
    pancakes:         [ "meal-planning", 340, 541, 689, 269 ],
    caesar_salad:     [ "meal-planning", 1064, 906, 689, 269 ],
    fajitas:          [ "meal-planning", 1787, 541, 689, 269 ],
    lasagna:          [ "meal-planning", 1787, 2371, 689, 269 ],
    tuesday:          [ "meal-planning", 118, 991, 153, 163 ],
    bacon:            [ "grocery-list", 111, 931, 600, 167 ],
    eggs:             [ "grocery-list", 111, 2192, 600, 167 ],
    ground_beef:      [ "grocery-list", 111, 2402, 600, 167 ],
    avocado:          [ "grocery-list", 111, 3243, 600, 155 ],
    generate_list:    [ "grocery-list", 1774, 67, 352, 76 ],
    macros:           [ "recipe-detail", 764, 293, 490, 493 ],
    recipe_name:      [ "recipe-detail", 62, 51, 649, 124 ],
    recipe_tag:       [ "recipe-detail", 1720, 292, 771, 271 ],
    ingredients:      [ "recipe-detail", 100, 1182, 697, 319 ],
    fall_bulbs:       [ "todo-list", 95, 651, 720, 166 ],
    furnace_filter:   [ "todo-list", 921, 1073, 720, 166 ],
    birthday_gift:    [ "todo-list", 1747, 840, 720, 166 ],
    spring_soccer:    [ "todo-list", 921, 1261, 720, 166 ],
    date_night:       [ "calendar", 1457, 1147, 236, 236 ],
    family_dinner:    [ "calendar", 1708, 956, 236, 233 ],
    soccer_practice:  [ "calendar", 202, 956, 236, 138 ],
    piano_lesson:     [ "calendar", 453, 861, 236, 68 ],
    october:          [ "calendar", 2052, 213, 439, 341 ],
    toilet_paper:     [ "restock", 93, 420, 722, 176 ],
    trash_bags:       [ "restock", 1745, 1019, 722, 258 ],
    coffee_beans:     [ "restock", 93, 1492, 722, 179 ],
    milk:             [ "restock", 920, 1492, 722, 179 ],
    mop_floors:       [ "chores", 673, 968, 268, 118 ],
    dust_surfaces:    [ "chores", 978, 968, 265, 291 ],
    water_plants:     [ "chores", 673, 1972, 268, 115 ],
    mow_lawn:         [ "chores", 1281, 2323, 265, 263 ],
    take_out_trash:   [ "chores", 1886, 1687, 268, 149 ],
    clean_bathrooms:  [ "chores", 2191, 968, 268, 398 ],
    calendar_step:    [ "plan-week", 148, 250, 291, 96 ],
    meals_step:       [ "plan-week", 532, 250, 247, 96 ],
    restock_step:     [ "plan-week", 915, 250, 291, 96 ],
    grocery_step:     [ "plan-week", 1299, 250, 309, 96 ],
    chores_step:      [ "plan-week", 1682, 250, 247, 96 ],
    todos_step:       [ "plan-week", 2065, 250, 260, 96 ]
  }.freeze

  def support_email_link
    mail_to SUPPORT_EMAIL
  end

  # The feature pages, for the marketing navbar's menu and the footer.
  def marketing_feature_links
    [
      [ "Plan your week",  feature_plan_week_path ],
      [ "Shared calendar", feature_calendar_path ],
      [ "Meal planning",   feature_meal_planning_path ],
      [ "Recipe bank",     feature_recipes_path ],
      [ "Restock list",    feature_restock_path ],
      [ "Grocery lists",   feature_grocery_lists_path ],
      [ "Chore chart",     feature_chores_path ],
      [ "To-do lists",     feature_todos_path ]
    ]
  end

  # The marketing pages' sign-up buttons. Before launch (Launch) sign-up is
  # closed, so they point at the launch mailing list instead.
  def signup_cta(label = "Get started", closed_label: "Join the launch list", **options)
    if Launch.registrations_open?
      link_to label, new_user_registration_path, **options
    else
      link_to closed_label, root_path(anchor: "launch-list"), **options
    end
  end

  # A screenshot of the app, swapped for its phone-sized version (when it
  # has one — see marketing:screenshots) on screens narrower than sm, and
  # for its "-dark" version when the page is in dark mode. The theme is the
  # "dark" class on <html> (layouts/_theme), not the device setting, so both
  # are in the page and CSS shows one; the hidden one is lazy, so it never loads.
  def marketing_screenshot(image, alt:, mobile_image: nil)
    screenshot_picture(image, mobile_image, alt:, theme_class: "dark:hidden") +
      screenshot_picture(dark_screenshot(image), mobile_image && dark_screenshot(mobile_image), alt:, theme_class: "hidden dark:block")
  end

  def marketing_tint(index) = MARKETING_TINTS[index % MARKETING_TINTS.size]

  # One card cut out of a screenshot (CUTOUTS). A background rather than an
  # <img>: a lazy image has no height until it loads, so shifted this far it
  # counts as off-screen and may never load. CSS shows the light or the dark
  # one, and browsers don't fetch the background of the hidden one.
  def marketing_cutout(name)
    screenshot, left, top, width, height = CUTOUTS.fetch(name)
    image = "marketing/#{screenshot}.webp"
    position = "background-size: #{percent(SCREENSHOT_WIDTH, width)} auto; " \
      "background-position: #{percent(left, SCREENSHOT_WIDTH - width)} #{percent(top, SCREENSHOT_HEIGHTS.fetch(screenshot) - height)}"

    safe_join([ [ image, "dark:hidden" ], [ dark_screenshot(image), "hidden dark:block" ] ].map do |source, theme_class|
      tag.span(class: [ theme_class, "rounded-[inherit]", ("block" if theme_class == "dark:hidden") ],
               style: "aspect-ratio: #{width} / #{height}; background-image: url('#{image_path(source)}'); #{position}")
    end)
  end

  private

  def percent(part, whole) = "#{(part * 100.0 / whole).round(3)}%"

  def screenshot_picture(image, mobile_image, alt:, theme_class:)
    img = image_tag(image, alt:, class: [ "w-full h-auto rounded-xl", theme_class ], loading: "lazy")
    return img unless mobile_image

    tag.picture { tag.source(media: "(max-width: 639px)", srcset: image_path(mobile_image)) + img }
  end

  # "marketing/chores.webp" → "marketing/chores-dark.webp"
  def dark_screenshot(image) = image.sub(/(\.\w+)\z/, '-dark\1')
end
