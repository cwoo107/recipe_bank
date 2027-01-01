# A household's to-do time for one week: what they've set aside (everyone's
# HouseholdMember#todo_minutes_budget together) against what's planned into
# it — everything still to do that week plus the time what's been completed
# took. Assigned to-dos come out of the assignee's time; unassigned ones out
# of whatever everyone has left. Feeds the highlights (todos/_highlights) and
# the Gantt (todos/_gantt).
class TodoBudget
  # How many people a highlighted to-do is offered to.
  MAX_CANDIDATES = 3

  attr_reader :household, :week_start

  def initialize(household, week_start = Todo.current_week_start(household))
    @household  = household
    @week_start = week_start
  end

  # Completed first (they've already used their time), then what's left in
  # the This Week column's order.
  def todos
    @todos ||= Todo.done_for_week(household, week_start).to_a +
               Todo.open_for_week(household, week_start).includes(:assignee).to_a
  end

  # The whole household's week.
  delegate :budget_minutes, :planned_minutes, to: :total

  # Each member's share of the week, owner first — without anyone who has no
  # to-do time and no to-dos (a to-do counts with or without an estimate).
  def member_shares
    @member_shares ||= all_member_shares.select { |share| share.budget_minutes.positive? || todos_by_assignee.key?(share.who.id) }
  end

  # Unassigned to-dos, against what everyone has left after their own. Someone
  # who's over has nothing left to give, but takes nothing from the others.
  def unassigned_share
    @unassigned_share ||= Share.new(budget_minutes:  all_member_shares.sum { |share| [ share.remaining_minutes, 0 ].max },
                                    planned_minutes: planned_minutes_for(nil))
  end

  # Whether there's anyone to share the to-dos with, whatever their time.
  def several_members? = all_member_shares.many?

  def shares = member_shares + [ unassigned_share ]

  # What's still to do that's worth acting on, in the column's order: to-dos
  # only one person has time for, and the lowest-priority ones wherever
  # there's more planned than time.
  def highlights
    @highlights ||= open_todos.filter_map do |todo|
      over = overfilled_shares[todo]
      next unless over || todo.assignee_id.nil?

      candidates = candidates_for(todo)
      Highlight.new(todo:, candidates:, over:) if over || candidates.any?
    end
  end

  # The highlights of each share that's over: people's first, then everyone's.
  def highlights_by_share
    by_share = highlights.select(&:over).group_by(&:over)
    [ *shares, total ].filter_map { |share| [ share, by_share[share] ] if by_share.key?(share) }
  end

  # The rest: unassigned to-dos that are only up for assigning.
  def assignable_highlights = highlights.reject(&:over)

  # The highlighted to-dos that put a member over — or, with no member, that
  # put everyone over: unassigned ones, or anyone's in a household of one.
  def postponable_todos(member = nil)
    overfilled_shares.select { |_todo, share| share.who == member }.keys
  end

  # Takes these to-dos off the week, back to the To-Do column — only the ones
  # that are postponable for the member (or, with none, for everyone).
  def postpone!(todos, member = nil)
    Todo.transaction do
      (postponable_todos(member) & todos).each do |todo|
        # Each move shifts the positions of the rest of the column.
        todo.reload.move_to_column!("todo")
        todo.apply_status_side_effects!("in_progress")
      end
    end
  end

  # ── Gantt data (consumed by gantt_controller.js) ──────────────────────
  #
  # The week's time as a run of hours, 0 to the time set aside (or further,
  # when more is planned). Each to-do takes up its own block of hours, one
  # after another in order, so the chart shows how far into the week's time
  # the plan reaches. The to-dos are grouped by whose time they come out of,
  # each group starting from 0 again — or are all in one unnamed group when
  # only one person has to-do time or to-dos.
  def gantt_data
    groups = gantt_groups
    {
      week_label: week_label,
      max_hours:  groups.select { |group| group[:rows].any? }.flat_map { |group| [ group[:budget_hours], group[:rows].last[:end] ] }.max.to_f,
      groups:     groups
    }
  end

  def current_week? = week_start == Todo.current_week_start(household)

  def week_label
    "#{week_start.strftime('%b %-d')} – #{(week_start + 6).strftime('%b %-d')}"
  end

  private

  def total
    @total ||= Share.new(budget_minutes:  all_member_shares.sum(&:budget_minutes),
                         planned_minutes: todos.sum(&:minutes_for_week))
  end

  def all_member_shares
    @all_member_shares ||= household.people.map do |member|
      Share.new(who: member, budget_minutes: member.todo_minutes_budget, planned_minutes: planned_minutes_for(member.id))
    end
  end

  def open_todos = todos.reject { |todo| todo.status == "done" }

  # The shares of the people a to-do could be given to, most time left first:
  # everyone else with enough time when it's someone's (up to
  # MAX_CANDIDATES); when it's unassigned, only a person who's the one choice.
  def candidates_for(todo)
    return [] unless todo.minutes_for_week.positive? && several_members?

    fits = all_member_shares.select { |share| share.who.id != todo.assignee_id && share.remaining_minutes >= todo.minutes_for_week }
    return fits.one? ? fits : [] if todo.assignee_id.nil?

    fits.sort_by.with_index { |share, index| [ -share.remaining_minutes, index ] }.first(MAX_CANDIDATES)
  end

  # Each to-do that's among the lowest priority of a share that's over, with
  # that share. To-dos without an estimate take no time, so they're left out.
  def overfilled_shares
    @overfilled_shares ||= todos_by_share.select { |share, _| share.over? }.each_with_object({}) do |(share, todos), overfilled|
      timed  = todos.select { |todo| todo.minutes_for_week.positive? }
      lowest = timed.map(&:priority_rank).min
      timed.each { |todo| overfilled[todo] = share if todo.priority_rank == lowest }
    end
  end

  # What's still to do in each share — or in the whole week, in a household
  # of one.
  def todos_by_share
    return { total => open_todos } unless several_members?

    by_assignee = open_todos.group_by(&:assignee_id)
    shares.index_with { |share| by_assignee.fetch(share.who&.id, []) }
  end

  def planned_minutes_for(assignee_id) = todos_by_assignee.fetch(assignee_id, []).sum(&:minutes_for_week)

  def todos_by_assignee = @todos_by_assignee ||= todos.group_by(&:assignee_id)

  def gantt_groups
    return [ { budget_hours: hours(budget_minutes), rows: gantt_rows(todos, budget_minutes) } ] unless member_shares.many?

    shares.map do |share|
      {
        name:         share.who&.name || "Unassigned",
        numbers:      "#{share.used_label} · #{share.left_label}",
        over:         share.over?,
        budget_hours: hours(share.budget_minutes),
        rows:         gantt_rows(todos_by_assignee.fetch(share.who&.id, []), share.budget_minutes)
      }
    end
  end

  def gantt_rows(todos, budget_minutes)
    cursor = 0
    todos.map do |todo|
      minutes = todo.minutes_for_week
      start   = cursor
      cursor += minutes
      {
        id:          todo.id,
        title:       todo.title,
        start:       hours(start),
        end:         hours(cursor),
        color:       todo.gantt_color,
        status:      todo.status,
        over:        minutes.positive? && cursor > budget_minutes,
        range_label: minutes.positive? ? "#{clock(start)} → #{clock(cursor)}" : "No estimate",
        meta:        todo.status == "done" ? "Completed · #{todo.actual_hm}" : "#{todo.priority_label} · #{todo.estimated_hm}"
      }
    end
  end

  def hours(minutes) = (minutes / 60.0).round(3)

  # A point in the week's hours: "0h", "1h 30m".
  def clock(minutes) = minutes.zero? ? "0h" : Todo.humanize_minutes(minutes)
end
