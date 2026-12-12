require "test_helper"

class ChoreTemplatesControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in users(:one) # alice, household :one
  end

  test "index lists the templates with an add button" do
    get chore_templates_url

    assert_response :success
    assert_select "#chore_template_admin h2", text: "Admin"
    assert_select "#chore_template_admin form[action=?] button[type=submit]", add_chore_template_path("admin"), count: 1, text: /Add to chore chart/
    # …whose text follows the ticked boxes (bulk_select_controller.js)
    assert_select "#chore_template_admin form button [data-bulk-select-target=label][data-none=?][data-one=?][data-other=?]",
                  "Add to chore chart", "Add 1 selected chore", "Add %{count} selected chores"
    assert_select "#chore_template_admin input[type=checkbox][name='chore_ids[]']", count: chore_templates(:admin).chores.size
  end

  test "a template the chart already has is marked as added" do
    chore_templates(:yard).add_to!(households(:one))
    get chore_templates_url

    assert_select "#chore_template_yard", text: /On your chart/
    assert_select "#chore_template_yard form", count: 0
  end

  test "a category with only some of the template's chores offers to add the rest" do
    get chore_templates_url

    # Standard Cleaning is a fixture category, with none of the template's chores.
    count = chore_templates(:standard_cleaning).chores.size
    assert_select "#chore_template_standard_cleaning button[type=submit]", text: /Add #{count} missing chores/
  end

  test "add copies the template onto the chart" do
    template = chore_templates(:home_maintenance)

    assert_difference -> { households(:one).chores.count } => template.chores.size do
      post add_chore_template_url(template)
    end
    assert_redirected_to weekly_chores_url(view: "table")
    assert_equal "Added #{template.chores.size} chores to \"Home Maintenance\" on your chore chart.", flash[:notice]
  end

  test "added weekly chores show on this week's board on their day" do
    post add_chore_template_url("standard_cleaning"), params: { chore_ids: [ chore_template_items(:standard_cleaning_2).id ] }
    get weekly_chores_url

    chore = households(:one).chores.find_by!(name: "Vacuum")
    instance = chore.weekly_chores.find_by!(week_start: Date.current.beginning_of_week)
    assert_equal "Wednesday", instance.scheduled_date.strftime("%A")
    assert_select "[id$=weekly_chore_#{instance.id}]"
  end

  test "add when everything's already there changes nothing" do
    template = chore_templates(:admin)
    template.add_to!(households(:one))

    assert_no_difference -> { households(:one).chores.count } do
      post add_chore_template_url(template)
    end
    assert_redirected_to chore_templates_url
  end

  test "unknown template is not found" do
    post add_chore_template_url("nope")
    assert_response :not_found
  end

  test "limited members can browse but not add" do
    sign_in users(:two) # bob, limited member of household :one
    get chore_templates_url
    assert_response :success
    assert_select "#chore_template_admin form", count: 0

    assert_no_difference -> { households(:one).chores.count } do
      post add_chore_template_url("admin")
    end
  end

  test "chores already on the chart are ticked, greyed out and can't be picked" do
    category = households(:one).chore_categories.create!(name: "admin") # any case
    households(:one).chores.create!(name: "PAY BILLS", frequency: "monthly", chore_category: category)
    pay_bills = chore_template_items(:admin_1)
    budget    = chore_template_items(:admin_2)
    get chore_templates_url

    assert_select "#chore_template_admin ##{dom_id(pay_bills)}" do
      assert_select "input[type=checkbox][checked][disabled]"
      assert_select "input[name='chore_ids[]']", count: 0
      assert_select "span", text: "Added"
    end
    assert_select "#chore_template_admin ##{dom_id(budget)} input[name='chore_ids[]'][value=?]", budget.id.to_s
    assert_select "#chore_template_admin button[type=submit]", text: /Add 5 missing chores/
  end

  test "add with ticked chores adds just those, with their tasks" do
    budget = chore_template_items(:admin_2)
    bills  = chore_template_items(:admin_1)

    assert_difference -> { households(:one).chores.count } => 2 do
      post add_chore_template_url("admin"), params: { chore_ids: [ budget.id, bills.id ] }
    end
    assert_redirected_to weekly_chores_url(view: "table")
    assert_equal "Added 2 chores to \"Admin\" on your chore chart.", flash[:notice]
    assert_equal budget.tasks, households(:one).chores.find_by!(name: "Review the budget").chore_tasks.map(&:name)
  end

  test "add ignores chores from other templates" do
    assert_no_difference -> { households(:one).chores.count } do
      post add_chore_template_url("admin"), params: { chore_ids: [ chore_template_items(:yard_1).id ] }
    end
    assert_redirected_to chore_templates_url
  end

  test "the library leaves out templates with no chores" do
    ChoreTemplate.create!(name: "Empty")
    get chore_templates_url
    assert_select "#chore_template_empty", count: 0
  end

  test "the chore chart links to the templates and prompts an empty chart" do
    get weekly_chores_url
    assert_select "a[href=?]", chore_templates_path, text: /Templates/
    assert_select "#chore_templates_prompt", count: 0

    households(:one).chores.destroy_all
    get weekly_chores_url
    assert_select "#chore_templates_prompt a[href=?]", chore_templates_path
  end
end
