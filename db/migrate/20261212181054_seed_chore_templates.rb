# Copies the template library from config/chore_templates.yml (its seed
# source) into the tables CreateChoreTemplates made, so every environment —
# production included, which only runs db:migrate on boot — starts with it.
#
# Safe to run again: a template whose key is already there is left exactly
# as it is (staff may have edited it), and only missing ones are added. Uses
# its own minimal models so later changes to ChoreTemplate can't break it.
class SeedChoreTemplates < ActiveRecord::Migration[8.1]
  class Template < ActiveRecord::Base
    self.table_name = "chore_templates"
  end

  class Item < ActiveRecord::Base
    self.table_name = "chore_template_items"
  end

  def up
    Template.reset_column_information
    Item.reset_column_information

    library  = YAML.load_file(Rails.root.join("config/chore_templates.yml"))
    existing = Template.pluck(:key).to_set
    position = Template.maximum(:position) || 0

    library.each do |key, attrs|
      next if existing.include?(key)

      template = Template.create!(key: key, name: attrs.fetch("name"), description: attrs["description"],
                                  position: position += 1)
      Array(attrs["chores"]).each.with_index(1) do |chore, index|
        Item.create!(chore_template_id: template.id, name: chore.fetch("name"),
                     frequency: chore.fetch("frequency").to_s, description: chore["description"],
                     weekday: chore["day"] && Date::DAYNAMES.index(chore["day"].to_s.capitalize),
                     tasks: Array(chore["tasks"]), position: index)
      end
    end
  end

  # The rows go with the tables when CreateChoreTemplates is rolled back.
  def down
  end
end
