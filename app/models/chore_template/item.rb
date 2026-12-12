# One chore in a ChoreTemplate — what becomes a Chore (with its ChoreTasks)
# when the template's added to a household. Validated like Chore, so every
# template chore copies cleanly.
#
# Tasks are a JSON list of names rather than rows of their own: they're only
# ever read and copied whole, in order, never queried or linked to, and a
# list keeps the admin form to one level of nesting (one task per line).
class ChoreTemplate::Item < ApplicationRecord
  belongs_to :template, class_name: "ChoreTemplate", foreign_key: :chore_template_id, inverse_of: :chores

  acts_as_list scope: :chore_template_id

  # weekday is 0–6 (Sunday first, like Chore#default_weekday), or nil for a
  # chore with no set day. Only weekly and biweekly chores keep one, as on
  # Chore (see Chore::RECURRING_FREQUENCIES).
  before_validation :forget_weekday, unless: :recurring?

  validates :name, presence: true
  validates :frequency, inclusion: { in: Chore::FREQUENCIES }
  validates :weekday, inclusion: { in: 0..6 }, allow_nil: true

  # Puts the chores in the order of the given ids (the admin form's
  # drag-and-drop) — call it on a template's chores so ids from other
  # templates are ignored.
  def self.put_in_order!(ids)
    transaction do
      Array(ids).each_with_index { |id, index| unscope(:order).where(id: id).update_all(position: index + 1) }
    end
  end

  def tasks = super || []

  # The admin form's tasks box: one task per line.
  def tasks_text = tasks.join("\n")

  def tasks_text=(text)
    self.tasks = text.to_s.lines.map(&:strip).compact_blank
  end

  def recurring?             = Chore::RECURRING_FREQUENCIES.include?(frequency)
  def frequency_label        = Chore::FREQUENCY_LABELS.fetch(frequency)
  def frequency_pill_classes = Chore::FREQUENCY_PILL_CLASSES.fetch(frequency)
  def day_name               = weekday && Date::DAYNAMES[weekday]

  private

  def forget_weekday
    self.weekday = nil
  end
end
