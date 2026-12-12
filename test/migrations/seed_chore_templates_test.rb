require "test_helper"
require Rails.root.join("db/migrate/20261212181054_seed_chore_templates")

# The data migration that copies config/chore_templates.yml into the
# template library.
class SeedChoreTemplatesTest < ActiveSupport::TestCase
  def migrate
    ActiveRecord::Migration.suppress_messages { SeedChoreTemplates.new.up }
  end

  def library = YAML.load_file(Rails.root.join("config/chore_templates.yml"))

  test "an empty library gets every template and chore from the file, in order" do
    ChoreTemplate.destroy_all
    migrate

    assert_equal library.keys, ChoreTemplate.ordered.pluck(:key)
    yard = ChoreTemplate.find_by!(key: "yard")
    assert_equal "Yard & Garden", yard.name
    assert_equal library["yard"]["chores"].map { _1["name"] }, yard.chores.map(&:name)
    mow = yard.chores.first
    assert_equal [ "weekly", 6, [ "Mow", "Edge", "Blow off walkways" ] ], [ mow.frequency, mow.weekday, mow.tasks ]
    assert ChoreTemplate.includes(:chores).all?(&:valid?)
  end

  test "templates already there are left as they are, and missing ones are added" do
    chore_templates(:admin).update!(name: "Paperwork")
    chore_templates(:yard).destroy!

    assert_difference -> { ChoreTemplate.count } => 1 do
      migrate
    end
    assert_equal "Paperwork", chore_templates(:admin).reload.name
    assert ChoreTemplate.exists?(key: "yard")
  end

  test "running it again changes nothing" do
    assert_no_difference [ "ChoreTemplate.count", "ChoreTemplate::Item.count" ] do
      migrate
    end
  end
end
