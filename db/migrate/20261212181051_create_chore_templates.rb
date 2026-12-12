# The chore template library, moved out of config/chore_templates.yml so
# staff can edit it (see ChoreTemplate). SeedChoreTemplates fills it.
class CreateChoreTemplates < ActiveRecord::Migration[8.1]
  def change
    create_table :chore_templates do |t|
      t.string :key, null: false
      t.string :name, null: false
      t.text :description
      t.integer :position
      t.timestamps
    end
    add_index :chore_templates, :key, unique: true
    add_index :chore_templates, :position

    create_table :chore_template_items do |t|
      t.references :chore_template, null: false, foreign_key: { on_delete: :cascade }
      t.string :name, null: false
      t.string :frequency, null: false
      t.text :description
      t.integer :weekday
      t.integer :position
      t.json :tasks, default: [], null: false
      t.timestamps
    end
  end
end
