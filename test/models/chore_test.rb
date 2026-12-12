require "test_helper"

class ChoreTest < ActiveSupport::TestCase
  test "requires a name and a valid frequency" do
    chore = Chore.new(household: households(:one))
    refute chore.valid?
    assert_includes chore.errors[:name], "can't be blank"

    chore.name = "Vacuum"
    chore.frequency = "yearly" # not one of the allowed values
    refute chore.valid?
    assert_includes chore.errors[:frequency], "is not included in the list"
  end

  test "is due immediately when never completed" do
    chore = chores(:one)
    chore.update!(last_completed_at: nil)

    assert chore.due?
    assert_equal Date.current, chore.next_due_on
  end

  test "next_due_on adds the frequency's interval to the last completion" do
    chore = chores(:one) # weekly
    chore.update!(last_completed_at: Date.current)

    assert_equal Date.current + 1.week, chore.next_due_on
    refute chore.due?
    assert chore.due?(as_of: Date.current + 1.week)
  end

  test "frequency intervals cover every supported frequency" do
    expectations = {
      "weekly" => 1.week, "biweekly" => 2.weeks, "monthly" => 1.month,
      "quarterly" => 3.months, "semiannually" => 6.months, "annually" => 1.year
    }

    expectations.each do |frequency, interval|
      chore = chores(:one)
      chore.update!(frequency: frequency, last_completed_at: Date.current)
      assert_equal Date.current + interval, chore.next_due_on, "expected #{frequency} to add #{interval}"
    end
  end

  test "due_soon excludes chores already on this week's list and chores not yet due" do
    household = households(:one)
    week_start = Date.current.beginning_of_week

    due_chore = chores(:one)
    due_chore.update!(last_completed_at: nil)

    not_due = household.chores.create!(name: "Wash windows", frequency: "quarterly", last_completed_at: Date.current)

    already_scheduled = household.chores.create!(name: "Mop floors", frequency: "weekly")
    household.weekly_chores.create!(chore: already_scheduled, week_start: week_start)

    due = Chore.due_soon(household, week_start: week_start)

    assert_includes due, due_chore
    refute_includes due, not_due
    refute_includes due, already_scheduled
  end

  test "due_soon excludes a recurring chore on its 'off' week (it's handled by auto-scheduling, not Due soon)" do
    household = households(:one)
    week_start = Date.current.beginning_of_week
    biweekly = household.chores.create!(name: "Mow lawn", frequency: "biweekly",
                                         default_weekday: (week_start + 2).wday, default_weekday_started_on: week_start)

    off_week = week_start + 7
    due = Chore.due_soon(household, week_start: off_week)

    refute_includes due, biweekly
  end

  test "auto_schedule_recurring! replicates a due chore onto its remembered weekday" do
    household = households(:one)
    week_start = Date.current.beginning_of_week
    wednesday = week_start + 2
    chore = household.chores.create!(name: "Vacuum", frequency: "weekly", default_weekday: wednesday.wday)

    Chore.auto_schedule_recurring!(household, week_start: week_start)

    weekly_chore = household.weekly_chores.find_by(chore: chore, week_start: week_start)
    assert_not_nil weekly_chore
    assert_equal wednesday, weekly_chore.scheduled_date
  end

  test "auto_schedule_recurring! skips chores without a remembered weekday" do
    household = households(:one)
    week_start = Date.current.beginning_of_week
    chore = household.chores.create!(name: "Vacuum", frequency: "weekly") # never scheduled

    Chore.auto_schedule_recurring!(household, week_start: week_start)

    assert_nil household.weekly_chores.find_by(chore: chore, week_start: week_start)
  end

  test "auto_schedule_recurring! recurs a weekly chore regardless of completion status" do
    household = households(:one)
    week_start = Date.current.beginning_of_week
    # Just completed today -> would NOT be "due" by completion-based reckoning,
    # but weekly chores recur on schedule regardless of that.
    chore = household.chores.create!(name: "Take out trash", frequency: "weekly",
                                      default_weekday: (week_start + 2).wday, last_completed_at: Date.current)

    Chore.auto_schedule_recurring!(household, week_start: week_start)

    assert_not_nil household.weekly_chores.find_by(chore: chore, week_start: week_start)
  end

  test "auto_schedule_recurring! never processes a non-recurring frequency, even if default_weekday is somehow set" do
    household = households(:one)
    week_start = Date.current.beginning_of_week
    # Bypasses the normal callback path on purpose, to prove auto_schedule_recurring!
    # itself is the guard, not just the thing that sets default_weekday.
    chore = household.chores.create!(name: "Deep clean", frequency: "quarterly", default_weekday: (week_start + 2).wday)

    Chore.auto_schedule_recurring!(household, week_start: week_start)

    assert_nil household.weekly_chores.find_by(chore: chore, week_start: week_start)
  end

  test "auto_schedule_recurring! does not duplicate a chore already on the week's list" do
    household = households(:one)
    week_start = Date.current.beginning_of_week
    chore = household.chores.create!(name: "Vacuum", frequency: "weekly", default_weekday: (week_start + 2).wday)
    household.weekly_chores.create!(chore: chore, week_start: week_start, scheduled_date: week_start + 4)

    assert_no_difference("WeeklyChore.count") do
      Chore.auto_schedule_recurring!(household, week_start: week_start)
    end
  end

  test "auto_schedule_recurring! schedules a biweekly chore on its 'on' week and skips its 'off' week" do
    household = households(:one)
    anchor_week = Date.current.beginning_of_week
    chore = household.chores.create!(name: "Mow lawn", frequency: "biweekly",
                                      default_weekday: (anchor_week + 2).wday, default_weekday_started_on: anchor_week)

    Chore.auto_schedule_recurring!(household, week_start: anchor_week)
    assert_not_nil household.weekly_chores.find_by(chore: chore, week_start: anchor_week), "should schedule on the anchor week"

    off_week = anchor_week + 7
    Chore.auto_schedule_recurring!(household, week_start: off_week)
    assert_nil household.weekly_chores.find_by(chore: chore, week_start: off_week), "should skip the very next week"

    on_week = anchor_week + 14
    Chore.auto_schedule_recurring!(household, week_start: on_week)
    assert_not_nil household.weekly_chores.find_by(chore: chore, week_start: on_week), "should resume two weeks after the anchor"
  end

  test "biweekly_due_on_week? treats the anchor week and every second week after as 'on'" do
    anchor_week = Date.current.beginning_of_week
    chore = chores(:one)
    chore.update!(default_weekday_started_on: anchor_week)

    assert chore.biweekly_due_on_week?(anchor_week)
    refute chore.biweekly_due_on_week?(anchor_week + 7)
    assert chore.biweekly_due_on_week?(anchor_week + 14)
    refute chore.biweekly_due_on_week?(anchor_week + 21)
  end

  test "due_soon includes chores coming due within the next month but not further out" do
    household = households(:one)
    week_start = Date.current.beginning_of_week

    soon = household.chores.create!(name: "Change filters", frequency: "monthly", last_completed_at: week_start - 20.days)
    later = household.chores.create!(name: "Clean gutters", frequency: "quarterly", last_completed_at: week_start - 10.days)

    due = Chore.due_soon(household, week_start: week_start)

    assert_includes due, soon
    refute_includes due, later
  end

  test "auto_schedule_recurring! never back-fills a week from before the remembered day was set" do
    household = households(:one)
    week_start = Date.current.beginning_of_week
    chore = household.chores.create!(name: "Vacuum", frequency: "weekly",
                                      default_weekday: (week_start + 3).wday, default_weekday_started_on: week_start)

    Chore.auto_schedule_recurring!(household, week_start: week_start - 7)

    assert_nil household.weekly_chores.find_by(chore: chore, week_start: week_start - 7)
  end

  test "reschedule_forward! moves this and later unfinished weeks, never earlier ones" do
    household = households(:one)
    week_start = Date.current.beginning_of_week
    chore = household.chores.create!(name: "Vacuum", frequency: "weekly",
                                      default_weekday: (week_start + 1).wday, default_weekday_started_on: week_start - 14)
    last_week = household.weekly_chores.create!(chore: chore, week_start: week_start - 7, scheduled_date: week_start - 6, this_week_only: true)
    this_week = household.weekly_chores.create!(chore: chore, week_start: week_start, scheduled_date: week_start + 1, this_week_only: true)

    chore.reschedule_forward!((week_start + 3).wday, from_week: week_start)

    assert_equal week_start - 6, last_week.reload.scheduled_date
    assert_equal week_start + 3, this_week.reload.scheduled_date
    assert_equal week_start, chore.reload.default_weekday_started_on
  end

  test "reschedule_forward! from a future week fills the weeks in between on the old day" do
    household = households(:one)
    week_start = Date.current.beginning_of_week
    chore = household.chores.create!(name: "Vacuum", frequency: "weekly",
                                      default_weekday: (week_start + 1).wday, default_weekday_started_on: week_start)

    chore.reschedule_forward!((week_start + 3).wday, from_week: week_start + 14)

    assert_equal week_start + 1, household.weekly_chores.find_by(chore: chore, week_start: week_start).scheduled_date
    assert_equal week_start + 8, household.weekly_chores.find_by(chore: chore, week_start: week_start + 7).scheduled_date
    chore.schedule_into_week!(week_start + 14)
    assert_equal week_start + 17, household.weekly_chores.find_by(chore: chore, week_start: week_start + 14).scheduled_date
  end

  test "switching to a non-recurring frequency forgets the remembered day" do
    chore = chores(:one)
    chore.update!(default_weekday: 2, default_weekday_started_on: Date.current.beginning_of_week)

    chore.update!(frequency: "monthly")

    assert_nil chore.default_weekday
    assert_nil chore.default_weekday_started_on
  end

  test "next_due_date follows the remembered day for a recurring chore" do
    week_start = Date.current.beginning_of_week
    chore = households(:one).chores.create!(name: "Vacuum", frequency: "weekly",
                                             default_weekday: (week_start + 3).wday, default_weekday_started_on: week_start)

    assert_equal week_start + 3, chore.next_due_date

    households(:one).weekly_chores.create!(chore: chore, week_start: week_start, scheduled_date: week_start + 3, completed: true)
    assert_equal week_start + 10, chore.next_due_date
  end

  test "chore category must belong to the same household" do
    chore = chores(:one)
    chore.chore_category = households(:two).chore_categories.first || households(:two).chore_categories.create!(name: "Other")

    refute chore.valid?
  end

  test "a daily chore gets a card on every day from the day it became daily" do
    travel_to Date.new(2026, 10, 21) do # a Wednesday
      week_start = Date.current.beginning_of_week
      chore = households(:one).chores.create!(name: "Feed the dog", frequency: "daily")
      assert_equal Date.current, chore.daily_since

      Chore.auto_schedule_recurring!(households(:one), week_start: week_start)
      assert_equal (Date.current..week_start + 6).to_a, chore.weekly_chores.order(:scheduled_date).pluck(:scheduled_date)

      # Idempotent, and a full week ahead gets all seven days.
      Chore.auto_schedule_recurring!(households(:one), week_start: week_start)
      Chore.auto_schedule_recurring!(households(:one), week_start: week_start + 7)
      assert_equal 5 + 7, chore.weekly_chores.count
    end
  end

  test "each day of a daily chore is checked off on its own" do
    travel_to Date.new(2026, 10, 21) do
      chore = households(:one).chores.create!(name: "Feed the dog", frequency: "daily")
      Chore.auto_schedule_recurring!(households(:one), week_start: Date.current.beginning_of_week)

      chore.weekly_chores.find_by!(scheduled_date: Date.current).mark_complete!

      assert chore.reload.weekly_chores.find_by!(scheduled_date: Date.current).completed?
      assert_not chore.weekly_chores.find_by!(scheduled_date: Date.current + 1).completed?
      assert_equal Date.current + 1, chore.next_due_date
    end
  end

  test "a daily chore never shows in Due soon" do
    chore = households(:one).chores.create!(name: "Feed the dog", frequency: "daily")
    assert_not chore.due_soon?(week_start: Date.current.beginning_of_week)
  end

  test "switching to daily swaps the chore's upcoming card for daily ones" do
    travel_to Date.new(2026, 10, 21) do
      week_start = Date.current.beginning_of_week
      chore = chores(:one) # weekly
      chore.weekly_chores.destroy_all
      households(:one).weekly_chores.create!(chore: chore, week_start: week_start, scheduled_date: week_start + 4)

      chore.update!(frequency: "daily")
      assert_empty chore.weekly_chores

      Chore.auto_schedule_recurring!(households(:one), week_start: week_start)
      assert_equal 5, chore.weekly_chores.count
    end
  end

  test "switching away from daily clears its upcoming days" do
    travel_to Date.new(2026, 10, 21) do
      chore = households(:one).chores.create!(name: "Feed the dog", frequency: "daily")
      Chore.auto_schedule_recurring!(households(:one), week_start: Date.current.beginning_of_week)
      chore.weekly_chores.find_by!(scheduled_date: Date.current).mark_complete!

      chore.update!(frequency: "weekly")

      assert_equal [ Date.current ], chore.weekly_chores.pluck(:scheduled_date) # the finished one stays
    end
  end

  # ── Table View sorting ──

  def sorted(column, direction = "asc", chores: households(:one).chores)
    Chore.sort_for_table(chores.to_a, column, direction, week_start: Date.new(2026, 10, 19)).map(&:name)
  end

  test "the table sorts by name, ascending or descending" do
    households(:one).chores.create!(name: "apple picking", frequency: "monthly")
    households(:one).chores.create!(name: "Zinc polish", frequency: "monthly")

    assert_equal sorted("name").sort_by(&:downcase), sorted("name")
    assert_equal sorted("name").reverse, sorted("name", "desc")
  end

  test "blank values go last whichever way a column's sorted" do
    bob = household_members(:one)
    households(:one).chores.update_all(assignee_id: nil)
    households(:one).chores.create!(name: "Assigned", frequency: "monthly", assignee: bob)

    assert_equal "Assigned", sorted("assignee").first
    assert_equal "Assigned", sorted("assignee", "desc").first
  end

  test "frequency sorts daily first, annually last, not alphabetically" do
    chores = %w[annually daily monthly weekly].map { |freq| households(:one).chores.create!(name: "#{freq} job", frequency: freq) }

    assert_equal [ "daily job", "weekly job", "monthly job", "annually job" ], sorted("frequency", chores: Chore.where(id: chores))
  end

  test "days sort from the household's week start" do
    week_start = Date.new(2026, 10, 19) # a Monday
    sunday = households(:one).chores.create!(name: "Sunday job", frequency: "weekly", default_weekday: 0)
    monday = households(:one).chores.create!(name: "Monday job", frequency: "weekly", default_weekday: 1)

    assert_equal [ "Monday job", "Sunday job" ],
                 Chore.sort_for_table([ sunday, monday ], "day", "asc", week_start:).map(&:name)
  end

  test "an unknown column sorts by name" do
    assert_equal sorted("name"), sorted("nonsense")
  end

  # ── Table View filters ──

  test "the table filters by category, frequency, day and assignee — or their absence" do
    household = households(:one)
    category  = chore_categories(:chores_one)
    bob       = household_members(:one)
    household.chores.update_all(chore_category_id: nil, assignee_id: nil)
    match = household.chores.create!(name: "Match", frequency: "weekly", default_weekday: 3, chore_category: category, assignee: bob)
    other = household.chores.create!(name: "Other", frequency: "monthly")

    filtered = ->(filters) { Chore.filter_for_table(household.chores, filters).pluck(:name).sort }

    assert_equal [ "Match" ], filtered.({ "category" => category.id.to_s })
    assert_equal [ "Match" ], filtered.({ "frequency" => "weekly", "day" => "3", "assignee" => bob.id.to_s })
    assert_includes filtered.({ "category" => "none" }), "Other"
    assert_not_includes filtered.({ "category" => "none" }), "Match"
    assert_includes filtered.({ "assignee" => "none", "day" => "none" }), "Other"
    assert_equal household.chores.count, Chore.filter_for_table(household.chores, { "frequency" => "hourly", "day" => "" }).count # unknown/blank ignored
  end

  # ── Table View search ──

  test "search matches name, description, category and task names, whatever the capitalization" do
    household = households(:one)
    household.chores.update_all(chore_category_id: nil)
    by_name     = household.chores.create!(name: "Polish Silver", frequency: "monthly")
    by_desc     = household.chores.create!(name: "Shine", description: "The silverware drawer", frequency: "monthly")
    by_category = household.chores.create!(name: "Dust", frequency: "weekly",
                                           chore_category: household.chore_categories.create!(name: "Silver Things"))
    by_task     = household.chores.create!(name: "Dining room", frequency: "weekly")
    by_task.chore_tasks.create!(name: "Wipe SILVER candlesticks")
    by_task.chore_tasks.create!(name: "Polish silver tray")

    found = household.chores.search("sILVer")

    assert_equal [ by_name, by_desc, by_category, by_task ].map(&:id).sort, found.ids.sort # one row each, even with two matching tasks
    assert_equal 4, found.count
  end

  test "search treats % and _ literally and a blank query as no search" do
    household = households(:one)
    discount = household.chores.create!(name: "Use the 50% coupon", frequency: "monthly")

    assert_equal [ discount ], household.chores.search("50%").to_a
    assert_equal [ discount ], household.chores.search("%").to_a
    assert_empty household.chores.search("_")
    assert_equal household.chores.count, household.chores.search("  ").count
  end

  test "search composes with the table filters and stays in the household" do
    household = households(:one)
    weekly  = household.chores.create!(name: "Kitchen sweep", frequency: "weekly")
    household.chores.create!(name: "Kitchen deep clean", frequency: "quarterly")
    households(:two).chores.create!(name: "Kitchen sweep", frequency: "weekly")

    assert_equal [ weekly ], Chore.filter_for_table(household.chores, { "frequency" => "weekly" }).search("kitchen").to_a
  end
end
