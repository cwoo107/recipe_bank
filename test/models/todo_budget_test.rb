require "test_helper"

class TodoBudgetTest < ActiveSupport::TestCase
  setup do
    @household = households(:one)
    @household.update!(todo_time_period: "week", todo_hours_per_week: 1)
    @alice = household_members(:alice) # the owner
    @bob   = household_members(:one)
  end

  test "an assigned to-do comes out of that person's time, leaving the rest for unassigned ones" do
    sam = add_member("Sam")
    add_member("Kim")
    add_member("Lee")
    plan("Clean gutters", 45, assignee: sam)

    budget = budget_for_week
    assert_equal 300, budget.budget_minutes
    assert_equal 45, budget.planned_minutes

    share = share_of(sam, budget)
    assert_equal [ 60, 45, 15, false ],
                 [ share.budget_minutes, share.planned_minutes, share.remaining_minutes, share.over? ]
    assert_equal [ 0, 60 ], [ share_of(@bob, budget).planned_minutes, share_of(@bob, budget).remaining_minutes ]

    assert_nil budget.unassigned_share.who
    assert_equal [ 255, 0 ], [ budget.unassigned_share.budget_minutes, budget.unassigned_share.planned_minutes ]
  end

  test "unassigned to-dos count against what everyone has left, not against anyone in particular" do
    plan("Paint", 30, assignee: @alice)
    plan("Rake", 80)

    budget = budget_for_week
    assert_equal [ 90, 80, 10, false ],
                 [ budget.unassigned_share.budget_minutes, budget.unassigned_share.planned_minutes,
                   budget.unassigned_share.remaining_minutes, budget.unassigned_share.over? ]
    assert_equal 0, share_of(@bob, budget).planned_minutes
  end

  test "someone who's over leaves nothing for unassigned to-dos, but takes nothing from the others" do
    plan("Build shed", 100, assignee: @alice)

    budget = budget_for_week
    assert_equal [ -40, true ], [ share_of(@alice, budget).remaining_minutes, share_of(@alice, budget).over? ]
    assert_equal 60, budget.unassigned_share.budget_minutes
  end

  test "someone with no to-do time adds nothing, and is only listed once something's planned for them" do
    kid = add_member("Kid", todo_minutes_per_week: 0)

    budget = budget_for_week
    assert_equal 120, budget.budget_minutes
    assert_equal [ @alice, @bob ], budget.member_shares.map(&:who)

    plan("Tidy toys", 10, assignee: kid)
    budget = budget_for_week
    assert_equal [ 0, 10, true ],
                 [ share_of(kid, budget).budget_minutes, share_of(kid, budget).planned_minutes, share_of(kid, budget).over? ]
    assert_equal 120, budget.unassigned_share.budget_minutes
  end

  test "with everyone's time taken and nothing unassigned, the unassigned share is empty rather than over" do
    plan("Paint", 60, assignee: @alice)
    plan("Fix fence", 60, assignee: @bob)

    share = budget_for_week.unassigned_share
    assert_equal [ 0, 0, false ], [ share.budget_minutes, share.planned_minutes, share.over? ]
  end

  test "members are listed owner first, then by name, with the unassigned share last" do
    add_member("Aaron")

    assert_equal [ "Alice", "Aaron", "Bob", nil ], budget_for_week.shares.map { |share| share.who&.name }
  end

  test "a daily amount is each person's, times seven" do
    @household.update!(todo_time_period: "day", minutes_per_day: 10)
    @bob.update!(todo_hours_per_week: 2)

    budget = budget_for_week
    assert_equal 70, share_of(@alice, budget).budget_minutes
    assert_equal 120, share_of(@bob, budget).budget_minutes
    assert_equal 190, budget.budget_minutes
  end

  test "a completed to-do still counts for its assignee, at the time it took" do
    todo = plan("Fix gate", 30, assignee: @bob)
    todo.update!(actual_time_to_complete: 50)
    todo.move_to_column!("done")
    todo.apply_status_side_effects!("in_progress")

    budget = budget_for_week
    assert_equal 50, share_of(@bob, budget).planned_minutes
    assert_equal 70, budget.unassigned_share.budget_minutes
  end

  # ── Highlights ──

  test "an unassigned to-do only one person has time for is highlighted with that person" do
    plan("Paint", 30, assignee: @alice)
    plan("Rake", 45)

    assert_equal [ [ "Rake", "Bob", nil ] ], highlights
  end

  test "exactly enough time left is enough" do
    plan("Paint", 15, assignee: @alice)
    plan("Fix fence", 20, assignee: @bob)
    plan("Rake", 45)

    assert_equal [ [ "Rake", "Alice", nil ] ], highlights
  end

  test "an unassigned to-do that two people have time for isn't highlighted" do
    plan("Rake", 45)

    assert_empty highlights
  end

  test "an unassigned to-do nobody has time for on their own isn't highlighted while there's time between them" do
    plan("Paint", 30, assignee: @alice)
    plan("Fix fence", 30, assignee: @bob)
    plan("Rake", 45)

    assert_empty highlights
  end

  test "an unassigned to-do without an estimate isn't highlighted" do
    plan("Paint", 60, assignee: @alice)
    plan("Rake", nil)
    plan("Sweep", 0)

    assert_empty highlights
  end

  test "someone who's over has their lowest-priority to-dos highlighted, ties included" do
    plan("Pay taxes", 40, assignee: @alice, priority: :urgent)
    plan("Paint", 20, assignee: @alice, priority: :medium)
    plan("Sort photos", 20, assignee: @alice, priority: :medium)
    plan("Fix fence", 30, assignee: @bob, priority: :low)

    assert_equal [ [ "Paint", "Bob", [ "Alice", "20m over" ] ], [ "Sort photos", "Bob", [ "Alice", "20m over" ] ] ], highlights
  end

  test "someone right at their time has nothing highlighted" do
    plan("Paint", 60, assignee: @alice, priority: :low)

    assert_empty highlights
  end

  test "to-dos that take no time, or are completed, aren't highlighted when someone's over" do
    plan("Call plumber", nil, assignee: @alice, priority: :low)
    plan("Build shed", 50, assignee: @alice, priority: :high)
    done = plan("Fix gate", 40, assignee: @alice, priority: :low)
    done.move_to_column!("done")
    done.apply_status_side_effects!("in_progress")

    assert_equal [ [ "Build shed", "Bob", [ "Alice", "30m over" ] ] ], highlights
  end

  test "unassigned to-dos over what everyone has left have their lowest priority highlighted" do
    plan("Paint", 60, assignee: @alice, priority: :low)
    plan("Fix fence", 30, assignee: @bob, priority: :low)
    plan("Rake", 35, priority: :medium)
    plan("Clean gutters", 40, priority: :high)

    assert_equal [ [ "Rake", nil, [ nil, "45m over" ] ] ], highlights
  end

  test "a to-do for one person comes with how much time they have left" do
    plan("Paint", 30, assignee: @alice)
    plan("Fix fence", 10, assignee: @bob)
    plan("Rake", 45)

    share = budget_for_week.highlights.sole.candidates.sole
    assert_equal [ @bob, "50m left" ], [ share.who, share.left_label ]
  end

  test "highlights go by share, people's before everyone's, apart from those only up for assigning" do
    plan("Rake", 50, priority: :low)
    plan("Sweep", 40, priority: :high)
    plan("Build shed", 90, assignee: @alice)

    budget = budget_for_week
    assert_equal [ [ "Alice", [ "Build shed" ] ], [ nil, [ "Rake" ] ] ],
                 budget.highlights_by_share.map { |share, list| [ share.who&.name, list.map { |highlight| highlight.todo.title } ] }
    assert_equal [ "Sweep" ], budget.assignable_highlights.map { |highlight| highlight.todo.title }
  end

  test "a to-do can be both over and right for one person" do
    plan("Paint", 60, assignee: @alice)
    plan("Rake", 40, priority: :low)
    plan("Clean gutters", 30, priority: :high)

    assert_equal [ [ "Rake", "Bob", [ nil, "10m over" ] ], [ "Clean gutters", "Bob", nil ] ], highlights
  end

  test "someone with no to-do time leaves the other as the one to assign to, whatever they have planned" do
    @bob.update!(todo_hours_per_week: 0)
    plan("Rake", 20)
    assert_equal [ [ "Rake", "Alice", nil ] ], highlights

    toys = plan("Tidy toys", nil, assignee: @bob)
    assert_equal [ [ "Rake", "Alice", nil ] ], highlights

    toys.update!(estimated_time_to_complete: 5)
    assert_equal [ [ "Rake", "Alice", nil ], [ "Tidy toys", "Alice", [ "Bob", "5m over" ] ] ], highlights
  end

  test "unassigned to-dos are over what's left even when only one person has time" do
    @bob.update!(todo_hours_per_week: 0)
    plan("Rake", 45, priority: :low)
    plan("Paint", 30, assignee: @alice, priority: :low)

    assert_equal [ [ "Rake", nil, [ nil, "15m over" ] ] ], highlights
  end

  test "someone with no time left, or over, is never the one to assign to" do
    plan("Paint", 60, assignee: @alice)
    plan("Build shed", 90, assignee: @bob, priority: :high)
    plan("Rake", 5)

    assert_empty budget_for_week.highlights.find { |highlight| highlight.todo.title == "Rake" }.candidates
  end

  test "in a household of one nothing is up for assigning, and the whole week can be over" do
    @bob.destroy!
    rake = plan("Rake", 45, priority: :low)
    assert_empty highlights

    plan("Paint", 30, assignee: @alice, priority: :medium)
    assert_equal [ [ "Rake", nil, [ nil, "15m over" ] ] ], highlights

    rake.update!(priority: :medium)
    assert_equal %w[Rake Paint], highlights.map(&:first)
    assert_equal %w[Rake Paint], budget_for_week.postponable_todos.map(&:title)
  end

  test "a to-do of someone over can go to anyone else with enough time, most time left first, three at most" do
    plan("Build shed", 70, assignee: @alice)
    plan("Call plumber", nil, assignee: @alice)
    assert_empty budget_for_week.highlights.sole.candidates

    add_member("Kid", todo_minutes_per_week: 0)
    add_member("Ann", todo_hours_per_week: 2)
    assert_equal [ [ "Build shed", "Ann", [ "Alice", "10m over" ] ] ], highlights

    { "Cal" => 3, "Dot" => 2, "Eve" => 4 }.each { |name, hours| add_member(name, todo_hours_per_week: hours) }
    assert_equal [ [ "Build shed", "Eve, Cal, Ann", [ "Alice", "10m over" ] ] ], highlights
  end

  test "someone's own to-dos are only offered to others when they're over" do
    plan("Paint", 60, assignee: @alice)

    assert_empty highlights
  end

  # ── Postponing ──

  test "the lowest-priority unassigned to-dos are postponable when everyone's over" do
    plan("Build shed", 90, assignee: @alice, priority: :low)
    plan("Rake", 35, priority: :medium)
    plan("Sweep", 20, priority: :medium)
    plan("Call plumber", nil, priority: :low)
    plan("Clean gutters", 40, priority: :high)

    assert_equal %w[Rake Sweep], budget_for_week.postponable_todos.map(&:title)
  end

  test "each person who's over has their own postponable to-dos, apart from everyone's" do
    plan("Rake", 60)
    assert_empty budget_for_week.postponable_todos

    plan("Build shed", 90, assignee: @alice, priority: :low)
    plan("Paint", 10, assignee: @alice, priority: :high)
    assert_empty budget_for_week.postponable_todos
    assert_equal [ "Build shed" ], budget_for_week.postponable_todos(@alice).map(&:title)
    assert_empty budget_for_week.postponable_todos(@bob)
  end

  test "postponing someone's to-dos leaves everyone else's, and who they're assigned to" do
    shed = plan("Build shed", 90, assignee: @alice)
    rake = plan("Rake", 90)

    budget_for_week.postpone!([ shed, rake ], @alice)

    assert_equal [ "todo", nil, @alice ], [ shed.reload.status, shed.planned_week, shed.assignee ]
    assert_equal "in_progress", rake.reload.status
  end

  test "postponing puts postponable to-dos at the bottom of the To-Do column, closing up the rest of the week's" do
    rake, paint, sweep, gutters = plan("Rake", 60, priority: :low), plan("Paint", 30, assignee: @alice, priority: :low),
                                  plan("Sweep", 60, priority: :low), plan("Clean gutters", 40, priority: :high)

    budget_for_week.postpone!([ rake, paint, sweep, gutters ])

    assert_equal [ [ "todo", nil ] ] * 2, [ rake, sweep ].map { |todo| todo.reload.values_at(:status, :planned_week) }
    assert_equal [ rake, sweep ], @household.todos.by_status("todo").last(2)
    assert_equal [ [ paint.id, 1 ], [ gutters.id, 2 ] ], @household.todos.by_status("in_progress").pluck(:id, :position)
  end

  # ── Gantt ──

  test "the Gantt groups to-dos by person, unassigned ones last, each group starting from 0" do
    plan("Paint", 30, assignee: @alice)
    plan("Rake", 15)
    plan("Fix fence", 15, assignee: @bob)
    plan("Call plumber", 15, assignee: @alice)

    alice, bob, unassigned = groups_for_week
    assert_equal [ "Alice", "45m / 1h · 15m left" ], alice.values_at(:name, :numbers)
    assert_equal [ [ "Paint", 0.0, 0.5 ], [ "Call plumber", 0.5, 0.75 ] ], blocks(alice)
    assert_equal [ "Bob", "15m / 1h · 45m left" ], bob.values_at(:name, :numbers)
    assert_equal [ [ "Fix fence", 0.0, 0.25 ] ], blocks(bob)
    assert_equal [ "Unassigned", "15m / 1h · 45m left" ], unassigned.values_at(:name, :numbers)
    assert_equal [ [ "Rake", 0.0, 0.25 ] ], blocks(unassigned)
  end

  test "a group's to-dos keep their order: completed first, then the column's" do
    plan("Paint", 30, assignee: @alice)
    done = plan("Fix gate", 15, assignee: @alice)
    done.move_to_column!("done")
    done.apply_status_side_effects!("in_progress")

    assert_equal [ [ "Fix gate", 0.0, 0.25 ], [ "Paint", 0.25, 0.75 ] ], blocks(groups_for_week.first)
  end

  test "a to-do is over on the Gantt when it runs past that person's time" do
    plan("Paint", 45, assignee: @alice)
    plan("Build shed", 45, assignee: @alice)
    plan("Fix fence", 60, assignee: @bob)

    alice, bob, = groups_for_week
    assert_equal [ 1.0, true, "1h 30m / 1h · 30m over" ], alice.values_at(:budget_hours, :over, :numbers)
    assert_equal [ false, true ], alice[:rows].map { |row| row[:over] }
    assert_equal [ 1.0, false, "1h / 1h · 0m left" ], bob.values_at(:budget_hours, :over, :numbers)
    assert_equal [ false ], bob[:rows].map { |row| row[:over] }
  end

  test "a to-do without an estimate isn't over on the Gantt, even after one that is" do
    plan("Build shed", 90, assignee: @alice)
    plan("Call plumber", nil, assignee: @alice)

    assert_equal [ true, false ], groups_for_week.first[:rows].map { |row| row[:over] }
  end

  test "unassigned to-dos on the Gantt go up against what everyone has left" do
    plan("Paint", 45, assignee: @alice)
    plan("Rake", 75)
    plan("Sort recycling", 10)

    unassigned = groups_for_week.last
    assert_equal 1.25, unassigned[:budget_hours]
    assert_equal [ false, true ], unassigned[:rows].map { |row| row[:over] }
  end

  test "the Gantt is as long as its longest group that has to-dos" do
    plan("Build shed", 90, assignee: @alice)
    @bob.update!(todo_hours_per_week: 5)
    assert_equal 1.5, budget_for_week.gantt_data[:max_hours]

    plan("Rake", 10)
    assert_equal 5.0, budget_for_week.gantt_data[:max_hours]
  end

  test "someone with time and nothing planned is on the Gantt with no to-dos" do
    plan("Paint", 30, assignee: @alice)

    bob = groups_for_week.second
    assert_equal [ "Bob", "0m / 1h · 1h left", [] ], bob.values_at(:name, :numbers, :rows)
  end

  test "someone with no to-do time is on the Gantt once they have a to-do, estimate or not" do
    kid = add_member("Kid", todo_minutes_per_week: 0)
    assert_not_includes groups_for_week.map { |group| group[:name] }, "Kid"

    plan("Tidy toys", nil, assignee: kid)
    group = groups_for_week.find { |g| g[:name] == "Kid" }
    assert_equal [ [ "Tidy toys", 0.0, 0.0 ] ], blocks(group)
    assert_equal 0.0, group[:budget_hours]
  end

  test "the Gantt is grouped when the only other person with a to-do has no time and no estimate" do
    @bob.update!(todo_hours_per_week: 0)
    plan("Tidy toys", nil, assignee: @bob)

    assert_equal [ "Alice", "Bob", "Unassigned" ], groups_for_week.map { |group| group[:name] }
  end

  test "with one person's time the Gantt is a single unnamed group against the household's time" do
    @bob.update!(todo_hours_per_week: 0)
    plan("Paint", 30, assignee: @alice)
    plan("Rake", 45)

    group = groups_for_week.sole
    assert_nil group[:name]
    assert_equal 1.0, group[:budget_hours]
    assert_equal 1.25, budget_for_week.gantt_data[:max_hours]
    assert_equal [ [ "Paint", 0.0, 0.5 ], [ "Rake", 0.5, 1.25 ] ], blocks(group)
    assert_equal [ false, true ], group[:rows].map { |row| row[:over] }
  end

  test "more people and to-dos don't take more queries" do
    plan("Paint", 30, assignee: @alice)
    plan("Rake", 45)
    few = count_queries { read_everything }

    3.times { |i| plan("Task #{i}", 10, assignee: add_member("Member #{i}")) }
    assert_equal few, count_queries { read_everything }
  end

  private

  def budget_for_week = TodoBudget.new(Household.find(@household.id))

  def groups_for_week = budget_for_week.gantt_data[:groups]

  def blocks(group) = group[:rows].map { |row| row.values_at(:title, :start, :end) }

  def share_of(member, budget) = budget.member_shares.find { |share| share.who == member }

  def add_member(name, **attributes) = @household.household_members.create!(name:, **attributes)

  # [ title, who it could be given to, "whose time: how far over" ]
  def highlights
    budget_for_week.highlights.map do |highlight|
      [ highlight.todo.title, highlight.candidates.map { |share| share.who.name }.join(", ").presence, highlight.over && [ highlight.over.who&.name, highlight.over.left_label ] ]
    end
  end

  def plan(title, minutes, assignee: nil, priority: :medium)
    @household.todos.create!(user: users(:one), title:, assignee:, priority:, status: "in_progress",
                             planned_week: Todo.current_week_start(@household), estimated_time_to_complete: minutes)
  end

  def read_everything
    budget = budget_for_week
    [ budget.gantt_data, budget.shares.map(&:over?), budget.highlights.map { |highlight| highlight.candidates.map { |share| share.who.name } }, budget.household.todo_minutes_budget ]
  end

  def count_queries(&)
    count = 0
    counter = ->(*, payload) { count += 1 unless payload[:name] == "SCHEMA" || payload[:cached] }
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record", &)
    count
  end
end
