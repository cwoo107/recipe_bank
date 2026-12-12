# What a household's Chore Chart already has, for checking template chores
# against: its category names and, under each, its chores' names — all
# compared case-insensitively. Loaded in one query, so the template library
# can mark every template's chores without a query per template.
class ChoreTemplate::ChartContents
  def initialize(household)
    @household = household
  end

  # Whether the household has a category with the template's name.
  def category?(template)
    names_by_category.key?(template.name.downcase)
  end

  # Whether the household has this template chore in the template's category.
  def on_chart?(template, item)
    names_by_category.fetch(template.name.downcase, Set.new).include?(item.name.downcase)
  end

  # The template's chores not on the chart yet; with only: (chore ids), just
  # those of them. Ids that aren't this template's chores match nothing.
  def missing(template, only: nil)
    chores = template.chores.reject { |item| on_chart?(template, item) }
    return chores if only.nil?

    ids = Array(only).map(&:to_s).to_set
    chores.select { |item| ids.include?(item.id.to_s) }
  end

  private

  def names_by_category
    @names_by_category ||= @household.chore_categories
      .left_joins(:chores)
      .pluck("chore_categories.name", "chores.name")
      .each_with_object({}) do |(category, chore), names|
        set = names[category.downcase] ||= Set.new
        set << chore.downcase if chore
      end
  end
end
