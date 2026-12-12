require "test_helper"

# The Chore Chart's template library (seeded from config/chore_templates.yml,
# as are the fixtures) and copying a template onto a household's chart.
class ChoreTemplateTest < ActiveSupport::TestCase
  setup do
    @household = households(:one)
  end

  test "new households start with an empty chore chart" do
    household = Household.create!(family_name: "New Household", owner: users(:one))

    assert_empty household.chore_categories
    assert_empty household.chores
  end

  test "every template's chores are valid" do
    assert ChoreTemplate.any?
    ChoreTemplate.includes(:chores).find_each do |template|
      assert template.valid?, "#{template.key}: #{template.errors.full_messages.to_sentence}"
      assert template.name.present?, "#{template.key} needs a name"
      assert template.chores.any?, "#{template.key} has no chores"
      template.chores.each do |chore|
        assert_includes Chore::FREQUENCIES, chore.frequency, "#{template.key}: #{chore.name}"
        # Only weekly/biweekly chores have a remembered day (Chore::RECURRING_FREQUENCIES),
        # and each of those should land on the chart on one.
        if Chore::RECURRING_FREQUENCIES.include?(chore.frequency)
          assert_includes 0..6, chore.weekday, "#{template.key}: #{chore.name} needs a valid day"
        else
          assert_nil chore.weekday, "#{template.key}: #{chore.name} is #{chore.frequency}, so it can't have a day"
        end
      end
    end
  end

  test "a new template's key is made from its name and kept through renames" do
    template = ChoreTemplate.create!(name: "Pet Care & Feeding")
    assert_equal "pet_care_feeding", template.key
    assert_equal ChoreTemplate.maximum(:position), template.position

    template.update!(name: "Pets")
    assert_equal "pet_care_feeding", template.reload.key
    assert_not ChoreTemplate.new(name: "Admin").valid?, "keys are unique"
  end

  test "template chores are validated like chores" do
    item = chore_templates(:admin).chores.new(name: "Feed the fish", frequency: "hourly")
    assert_not item.valid?
    assert item.errors.of_kind?(:frequency, :inclusion)

    item.frequency = "weekly"
    item.weekday = 7
    assert_not item.valid?
    item.weekday = 3
    assert item.valid?

    item.frequency = "monthly"
    item.validate
    assert_nil item.weekday, "only weekly and biweekly chores keep a day"
  end

  test "tasks are edited one per line" do
    item = ChoreTemplate::Item.new(tasks_text: "  Load \n\nRun\r\nUnload\n")
    assert_equal [ "Load", "Run", "Unload" ], item.tasks
    assert_equal "Load\nRun\nUnload", item.tasks_text
  end

  test "deleting a template leaves chores households copied from it" do
    template = chore_templates(:admin)
    template.add_to!(@household)

    assert_no_difference -> { @household.chores.count } do
      template.destroy!
    end
    assert_equal 0, ChoreTemplate::Item.where(chore_template_id: template.id).count
  end

  test "put_in_order! reorders the templates" do
    yard, admin = chore_templates(:yard), chore_templates(:admin)
    ChoreTemplate.put_in_order!([ yard.id, admin.id ] + ChoreTemplate.where.not(id: [ yard.id, admin.id ]).ids)
    assert_equal [ yard, admin ], ChoreTemplate.ordered.first(2)
  end

  test "adding a template copies the category and its chores, frequencies and tasks" do
    template = chore_templates(:admin)

    category = assert_difference -> { @household.chore_categories.count } => 1,
                                 -> { @household.chores.count } => template.chores.size do
      template.add_to!(@household)
    end

    assert_equal "Admin", category.name
    assert_equal @household.chore_categories.maximum(:position), category.position
    template.chores.each do |item|
      chore = category.chores.find_by!(name: item.name)
      assert_equal item.frequency, chore.frequency
      assert_equal item.tasks, chore.chore_tasks.map(&:name)
      assert_nil chore.assignee
    end
  end

  test "weekly and biweekly chores go on the chart on their day from this week" do
    template = chore_templates(:yard)
    template.add_to!(@household)
    week_start = Date.current.beginning_of_week

    mow  = @household.chores.find_by!(name: "Mow the lawn")
    weed = @household.chores.find_by!(name: "Weed garden beds")
    assert_equal 6, mow.default_weekday
    assert_equal 0, weed.default_weekday
    assert_equal week_start, weed.default_weekday_started_on

    Chore.auto_schedule_recurring!(@household, week_start: week_start)
    assert_equal [ mow.default_weekday_in(week_start) ], mow.weekly_chores.where(week_start: week_start).pluck(:scheduled_date)
    assert weed.weekly_chores.exists?(week_start: week_start)
    assert_not weed.scheduled_on_week?(week_start + 7), "biweekly skips next week"

    trim = @household.chores.find_by!(name: "Trim hedges and shrubs")
    assert_nil trim.default_weekday
    assert_includes Chore.due_soon(@household, week_start: week_start), trim
  end

  test "adding into an existing category of the same name skips chores it already has" do
    category = chore_categories(:standard_cleaning_one)
    @household.chores.create!(name: "clean bathrooms", frequency: "monthly", chore_category: category)
    template = chore_templates(:standard_cleaning)

    assert_equal template.chores.size - 1, template.missing_chores_for(@household).size
    assert_no_difference -> { @household.chore_categories.count } do
      assert_difference -> { category.chores.count } => template.chores.size - 1 do
        assert_equal category, template.add_to!(@household)
      end
    end
    assert_equal "monthly", category.chores.find_by!(name: "clean bathrooms").frequency
  end

  test "adding a template twice doesn't duplicate anything" do
    template = chore_templates(:deep_cleaning)
    template.add_to!(@household)

    assert_empty template.missing_chores_for(@household)
    assert_no_difference [ -> { @household.chores.count }, -> { ChoreTask.count } ] do
      template.add_to!(@household)
    end
  end

  test "adding a selection copies just those chores, scheduled on their day" do
    template = chore_templates(:yard)
    mow, trim = chore_template_items(:yard_1), chore_template_items(:yard_3)

    category = assert_difference -> { @household.chores.count } => 2 do
      template.add_to!(@household, only: [ mow.id, trim.id.to_s ])
    end
    assert_equal [ mow.name, trim.name ].sort, category.chores.pluck(:name).sort
    assert_equal 6, category.chores.find_by!(name: mow.name).default_weekday
    assert_equal mow.tasks, category.chores.find_by!(name: mow.name).chore_tasks.map(&:name)
    assert_equal template.chores.size - 2, template.missing_chores_for(@household).size
  end

  test "a selection skips chores the household already has" do
    template = chore_templates(:standard_cleaning)
    bathrooms, vacuum = chore_template_items(:standard_cleaning_1), chore_template_items(:standard_cleaning_2)
    @household.chores.create!(name: "Clean Bathrooms", frequency: "monthly", chore_category: chore_categories(:standard_cleaning_one))

    assert_difference -> { @household.chores.count } => 1 do
      template.add_to!(@household, only: [ bathrooms.id, vacuum.id ])
    end
  end

  test "a selection of other templates' chores adds nothing" do
    assert_empty chore_templates(:admin).missing_chores_for(@household, only: [ chore_template_items(:yard_1).id ])
    assert_no_difference -> { @household.chores.count } do
      chore_templates(:admin).add_to!(@household, only: [ chore_template_items(:yard_1).id ])
    end
  end

  test "an empty selection adds nothing" do
    assert_no_difference [ -> { @household.chores.count }, -> { @household.chore_categories.count } ] do
      assert_nil chore_templates(:admin).add_to!(@household, only: [])
    end
  end
end
