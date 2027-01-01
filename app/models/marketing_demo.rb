# "The Parkers": a made-up household with a full week of meals, chores, to-dos,
# restock items and calendars. The marketing site's and the app stores'
# screenshots are taken from it, so no real family's data is ever shown.
# Built with bin/rails marketing:demo_household.
module MarketingDemo
  EMAIL = "demo@homemakershaven.invalid".freeze

  RECIPES = {
    breakfast: [ "Pancakes", "Overnight Oats", "Egg & Cheese Breakfast Burritos", "Scrambled Eggs & Toast", "Waffles", "Egg Muffins", "Oatmeal" ],
    lunch:     [ "Turkey Sandwiches", "Chicken Caesar Salad", "Quesadillas", "Tomato Soup", "BLT Sandwiches", "Pasta Salad", "Chicken Salad Sandwiches" ],
    dinner:    [ "Chicken Fajitas", "Spaghetti and Meatballs", "Beef Tacos", "Chicken Stir-Fry", "Shepherd's Pie", "Lasagna", "BBQ Chicken" ]
  }.freeze

  TODOS = [
    # title, priority, minutes, status, tags
    [ "Schedule Maya's dentist cleaning", :high,   20,  "in_progress", %w[Kids] ],
    [ "Return library books",             :medium, 30,  "in_progress", %w[Errands] ],
    [ "Replace the furnace filter",       :urgent, 30,  "in_progress", %w[House] ],
    [ "Sign Leo up for spring soccer",    :high,   30,  "in_progress", %w[Kids] ],
    [ "Clean out the garage",             :medium, 180, "in_progress", %w[House] ],
    [ "Renew car registration",           :high,   30,  "done",        %w[Errands Paperwork] ],
    [ "Order Grandma's birthday gift",    :medium, 30,  "done",        %w[Family] ],
    [ "Plant the fall bulbs",             :low,    90,  "todo",        %w[Yard] ],
    [ "Paint the guest room",             :low,    480, "todo",        %w[House] ],
    [ "Book the summer cabin",            :medium, 45,  "todo",        %w[Family] ],
    [ "Sort the kids' outgrown clothes",  :low,    120, "todo",        %w[Kids] ]
  ].freeze

  RESTOCK = {
    "Pantry"               => [ [ "Coffee beans", "Peet's Major Dickason's", "Costco", true ], [ "Olive oil", "Kirkland", "Costco", false ],
                                [ "Peanut butter", "Jif", "Target", true ], [ "Rice", "Lundberg", "Costco", false ], [ "Pasta", "Barilla", "Target", false ] ],
    "Kitchen"              => [ [ "Dish soap", "Dawn", "Target", true ], [ "Paper towels", "Bounty", "Costco", true ],
                                [ "Dishwasher pods", "Cascade", "Costco", false ], [ "Trash bags", "Glad", "Amazon", false ] ],
    "Bathrooms"            => [ [ "Toilet paper", "Charmin", "Costco", true ], [ "Hand soap", "Method", "Target", false ], [ "Toothpaste", "Crest", "Target", true ] ],
    "Laundry Room"         => [ [ "Laundry detergent", "Tide Free & Gentle", "Amazon", false ], [ "Dryer sheets", "Bounce", "Target", false ] ],
    "Refrigerator/Freezer" => [ [ "Milk", "Horizon Organic", nil, true ], [ "Butter", "Kerrygold", "Costco", false ], [ "Frozen berries", "Kirkland", "Costco", false ] ]
  }.freeze

  # Three synced calendars, so the shots show how they come together.
  CALENDARS = {
    family: { name: "Parker Family", provider: "google",  color: "seafoam" },
    work:   { name: "Sam — Work",    provider: "outlook", color: "honey" },
    sports: { name: "Kids' Sports",  provider: "ical",    color: "dusty-rose" }
  }.freeze

  EVENTS = [
    # calendar, day offset from week start, title, hour, minutes long (no hour: all day)
    [ :sports, 0, "Leo — soccer practice",     17, 90 ], [ :family, 1, "Maya — piano lesson", 16, 45 ], [ :sports, 2, "Leo — soccer practice", 17, 90 ],
    [ :family, 2, "Parent–teacher conference", 15, 30 ], [ :family, 3, "Book club",            19, 120 ], [ :family, 4, "Movie night", 19, 120 ],
    [ :sports, 5, "Leo's soccer game",         14, 90 ], [ :family, 5, "Farmers market",       9, 60 ], [ :family, 6, "Dinner at Grandma's", 17, 150 ],
    [ :sports, 1, "Maya — swim practice",      17, 60 ], [ :sports, 3, "Maya — swim practice", 17, 60 ],
    [ :work,   0, "Quarterly planning",        13, 90 ], [ :work,   1, "Client call",         13, 60 ], [ :work,   2, "1:1 with Dana",       12, 30 ],
    [ :work,   3, "Design review",             14, 60 ], [ :work,   4, "Team lunch",          12, 60 ],
    # A full Saturday, for the phone screenshot's day view.
    [ :family, 5, "Maya — birthday party",     11, 120 ], [ :family, 5, "Grocery pickup",      16, 30 ], [ :family, 5, "Date night",          19, 150 ],
    [ :family, 4, "Teacher in-service — no school", nil, nil ]
  ].freeze

  def self.build!(password: SecureRandom.base58(24))
    library = Recipe.publicly_visible.where(featured: true).or(Recipe.publicly_visible).index_by(&:title)

    ActiveRecord::Base.transaction do
      user = User.create!(email: EMAIL, password:, household_family_name: "The Parkers")
      household = user.household
      household.update!(time_zone: "Central Time (US & Canada)", family_size: 4, comped_until: 10.years.from_now,
                        todo_minutes_per_week: 2 * 60)
      household.owner_member.update!(name: "Sam", color: "olive", todo_minutes_per_week: 6 * 60)
      jordan = household.invite_member(name: "Jordan", color: "seafoam")
      jordan.update!(role: :admin)
      maya = household.invite_member(name: "Maya", color: "honey").tap { |member| member.update!(child: true, todo_minutes_per_week: 0) }
      leo  = household.invite_member(name: "Leo", color: "mauve").tap { |member| member.update!(child: true, todo_minutes_per_week: 0) }
      people = [ household.owner_member, jordan, maya, leo ]

      week = Date.current.beginning_of_week(household.week_start_symbol)

      # Recipes and a full week of meals.
      copies = RECIPES.transform_values do |titles|
        titles.filter_map { |title| library[title]&.duplicate_for(user) }
      end
      7.times do |day|
        RECIPES.each_key do |meal|
          recipe = copies[meal][day % copies[meal].size] or next
          household.meals.create!(user:, date: week + day, meal_name: meal.to_s.capitalize, recipe:, servings: 4)
        end
      end

      # To-dos, some planned for this week and a couple already done.
      TODOS.each_with_index do |(title, priority, minutes, status, tags), index|
        todo = household.todos.create!(user:, title:, priority:, estimated_time_to_complete: minutes,
                                       assignee: people[index % 2], tag_names: tags.join(", "))
        todo.move_to_column!(status)
        todo.apply_status_side_effects!("todo", week:)
      end

      # Chores from the template library, handed out round the family.
      %w[standard_cleaning chores yard].each { |key| ChoreTemplate.find_by(key:)&.add_to!(household) }
      household.chores.order(:id).each_with_index do |chore, index|
        attributes = { assignee: people[index % people.size] }
        attributes[:default_weekday] = index % 7 if chore.frequency.in?(Chore::RECURRING_FREQUENCIES)
        chore.update!(attributes)
      end
      Chore.auto_schedule_recurring!(household, week_start: week)
      household.weekly_chores.where(week_start: week, scheduled_date: ...Date.current).find_each(&:mark_complete!)

      # Restock checklist, with stores, and a few things running low.
      RESTOCK.each do |category_name, items|
        category = household.restock_categories.find_or_create_by!(name: category_name)
        items.each_with_index do |(name, brand, store, low), index|
          item = household.restock_items.create!(user:, restock_category: category, name:, brand:, store_names: store.to_s)
          # Checked this week — all but the odd one still waiting for a look.
          if low then item.mark_restock!
          elsif index != 3 then item.mark_stocked!
          end
        end
      end

      # The family, work and kids' sports calendars for the week. No iCal
      # links, so nothing tries to sync them (the link is otherwise required).
      sources = CALENDARS.transform_values do |attributes|
        household.calendar_sources.new(user:, **attributes).tap do |source|
          source.last_synced_at = Time.current
          source.save!(validate: false)
        end
      end
      Time.use_zone(household.zone) do
        EVENTS.each do |calendar, offset, title, hour, minutes|
          events = sources.fetch(calendar).calendar_events
          day = week + offset
          if hour
            starts = Time.zone.local(day.year, day.month, day.day, hour)
            events.create!(household:, user:, title:, starts_at: starts, ends_at: starts + minutes.minutes)
          else
            events.create!(household:, user:, title:, all_day: true,
                           starts_at: day.beginning_of_day, ends_at: day.end_of_day)
          end
        end
      end
    end
  end
end
