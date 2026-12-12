# A ready-made chore category from the template library — "Admin", "Deep
# Cleaning" and so on, each with a set of chores. Adding one to a household
# works like saving a public recipe: the category and its chores (frequency,
# description and tasks) are copied onto the household's Chore Chart, where
# they're the household's own to edit like any other. Editing or deleting a
# template later (Admin::ChoreTemplatesController) never touches those
# copies.
#
# Staff edit templates in the admin section; the first set was seeded from
# config/chore_templates.yml (see the SeedChoreTemplates migration).
class ChoreTemplate < ApplicationRecord
  has_many :chores, -> { order(:position, :id) }, class_name: "ChoreTemplate::Item",
           dependent: :destroy, inverse_of: :template
  accepts_nested_attributes_for :chores, allow_destroy: true,
                                         reject_if: ->(attrs) { attrs["id"].blank? && attrs["name"].blank? }

  # The key is permanent — it's in the library's URLs — so it's made from
  # the name once, when the template's created, and kept through renames.
  before_validation :assign_key, on: :create
  acts_as_list

  validates :name, presence: true
  validates :key, presence: true, uniqueness: true, format: { with: /\A[a-z0-9_]+\z/ }

  scope :ordered, -> { order(:position, :id) }
  # Templates with something to add — an empty one isn't worth listing.
  scope :listed, -> { where(id: ChoreTemplate::Item.select(:chore_template_id)) }

  def to_param = key

  # Puts the templates in the order of the given ids (the admin list's
  # drag-and-drop). Ids that aren't templates are ignored.
  def self.put_in_order!(ids)
    transaction do
      Array(ids).each_with_index { |id, index| unscope(:order).where(id: id).update_all(position: index + 1) }
    end
  end

  # The household's category with this template's name, if it has one.
  def category_in(household)
    household.chore_categories.find_by("LOWER(name) = ?", name.downcase)
  end

  # This template's chores the household doesn't have in its matching
  # category yet — all of them when it has no such category. With only:
  # (chore ids), just those of them; ids of other templates' chores are
  # ignored.
  def missing_chores_for(household, only: nil)
    ChartContents.new(household).missing(self, only:)
  end

  # Copies this template's missing chores (or just those of them picked —
  # see missing_chores_for) onto the household's chart and returns the
  # category. If the household already has a category with this name, the
  # chores go into it, skipping any it already has — so adding a template
  # twice doesn't double anything up. Weekly and biweekly chores with a day
  # are scheduled on it from this week on, as if dragged there on the board;
  # daily ones are on the board every day anyway, and the rest wait in
  # Coming up until they're due. With nothing to add, nothing's created —
  # not even the category.
  def add_to!(household, only: nil)
    ChoreCategory.transaction do
      missing  = missing_chores_for(household, only:)
      return category_in(household) if missing.empty?

      category = category_in(household) || household.chore_categories.create!(name: name)

      missing.each do |item|
        chore = household.chores.create!(name: item.name, frequency: item.frequency,
                                         description: item.description, chore_category: category)
        item.tasks.each { |task| chore.chore_tasks.create!(name: task) }
        chore.reschedule_forward!(item.weekday, from_week: Date.current.beginning_of_week) if item.weekday
      end

      category
    end
  end

  private

  def assign_key
    self.key = name.to_s.parameterize(separator: "_") if key.blank?
  end
end
