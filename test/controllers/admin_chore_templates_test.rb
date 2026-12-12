require "test_helper"

# Staff editing the Chore Chart's template library (Admin::ChoreTemplatesController).
class AdminChoreTemplatesTest < ActionDispatch::IntegrationTest
  setup do
    @admin = users(:three).tap { |user| user.update!(app_admin: true) } # carol, owner of household two
    @template = chore_templates(:admin)
    sign_in @admin
  end

  test "non-admins get a 404" do
    # (A 404 doesn't save the session, so sign in again before each request.)
    sign_in users(:one)
    get admin_chore_templates_path
    assert_response :not_found

    sign_in users(:one)
    patch admin_chore_template_path(@template), params: { chore_template: { name: "Changed" } }
    assert_response :not_found

    sign_in users(:one)
    assert_no_difference "ChoreTemplate.count" do
      delete admin_chore_template_path(@template)
    end
    assert_response :not_found
    assert_equal "Admin", @template.reload.name
  end

  test "the navbar links to the list, which shows every template in order" do
    get admin_chore_templates_path
    assert_response :success
    assert_select "#admin_navbar a[href=?]", admin_chore_templates_path, text: "Chore templates"
    assert_select "#admin_chore_templates li[data-reorder-id]", count: ChoreTemplate.count
    assert_select "#admin_chore_templates li:first-child", text: /Standard Cleaning/
    assert_select "#admin_chore_templates form[action=?] button[data-turbo-confirm*='keep their chores']",
                  admin_chore_template_path(@template)
  end

  test "creating a template with chores" do
    get new_admin_chore_template_path
    assert_response :success

    assert_difference -> { ChoreTemplate.count } => 1, -> { ChoreTemplate::Item.count } => 2 do
      post admin_chore_templates_path, params: { chore_template: {
        name: "Pet Care", description: "Furry friends",
        chores_attributes: {
          "0" => { name: "Feed the cat", frequency: "daily", weekday: "", tasks_text: "Wet food\nWater" },
          "1" => { name: "Clean the litter box", frequency: "weekly", weekday: "2" },
          "2" => { name: "", frequency: "weekly" } # a blank row is skipped
        }
      } }
    end

    template = ChoreTemplate.find_by!(key: "pet_care")
    assert_redirected_to edit_admin_chore_template_path(template)
    assert_equal [ "Feed the cat", "Clean the litter box" ], template.chores.map(&:name)
    assert_equal [ "Wet food", "Water" ], template.chores.first.tasks
    assert_equal 2, template.chores.last.weekday
  end

  test "an invalid template is shown again with its errors" do
    assert_no_difference "ChoreTemplate.count" do
      post admin_chore_templates_path, params: { chore_template: {
        name: "Bad", chores_attributes: { "0" => { name: "Juggle", frequency: "hourly" } }
      } }
    end
    assert_response :unprocessable_content
    assert_select "#chore_template_errors", text: /Chores frequency is not included/
  end

  test "editing a template and its chores, without changing its key or anyone's chart" do
    @template.add_to!(households(:one))
    bills, budget, mail = chore_template_items(:admin_1), chore_template_items(:admin_2), chore_template_items(:admin_3)

    get edit_admin_chore_template_path(@template)
    assert_response :success
    assert_select "#chore_template_chores [data-reorder-id=?]", bills.id.to_s
    assert_select "#chore_template_chores[data-nested-form-template]"

    patch admin_chore_template_path(@template), params: { chore_template: {
      name: "Paperwork", key: "hacked",
      chores_attributes: {
        "0" => { id: bills.id, name: "Pay the bills", tasks_text: "Gas\nPower" },
        "1" => { id: budget.id, _destroy: "1" },
        "2" => { id: mail.id, frequency: "biweekly", weekday: "1" },
        "3" => { name: "File taxes", frequency: "annually" }
      }
    } }
    assert_redirected_to edit_admin_chore_template_path("admin")

    @template.reload
    assert_equal [ "Paperwork", "admin" ], [ @template.name, @template.key ]
    assert_equal [ "Gas", "Power" ], bills.reload.tasks
    assert_not ChoreTemplate::Item.exists?(budget.id)
    assert_equal [ "biweekly", 1 ], [ mail.reload.frequency, mail.weekday ]
    assert_equal "File taxes", @template.chores.last.name

    category = households(:one).chore_categories.find_by!(name: "Admin")
    assert category.chores.exists?(name: "Pay bills"), "households keep their own copies"
    assert category.chores.exists?(name: "Review the budget")
  end

  test "deleting a template leaves households' chores alone" do
    @template.add_to!(households(:one))

    assert_difference -> { ChoreTemplate.count } => -1, -> { households(:one).chores.count } => 0 do
      delete admin_chore_template_path(@template)
    end
    assert_redirected_to admin_chore_templates_path
  end

  test "reordering templates and a template's chores" do
    yard = chore_templates(:yard)
    order = [ yard.id, @template.id ] + ChoreTemplate.where.not(id: [ yard.id, @template.id ]).ids
    post reorder_admin_chore_templates_path, params: { order: }, as: :json
    assert_response :ok
    assert_equal [ yard, @template ], ChoreTemplate.ordered.first(2)

    bills, budget = chore_template_items(:admin_1), chore_template_items(:admin_2)
    other = chore_template_items(:yard_1)
    post reorder_chores_admin_chore_template_path(@template), params: { order: [ budget.id, bills.id, other.id ] }, as: :json
    assert_response :ok
    assert_equal [ budget, bills ], @template.chores.reload.first(2)
    assert_equal 1, other.reload.position, "another template's chore is left alone"
  end

  test "the pages stay editable while viewing as someone" do
    post admin_user_impersonation_path(users(:one))

    patch admin_chore_template_path(@template), params: { chore_template: { name: "Paperwork" } }
    assert_redirected_to edit_admin_chore_template_path(@template)
    assert_equal "Paperwork", @template.reload.name
  end
end
