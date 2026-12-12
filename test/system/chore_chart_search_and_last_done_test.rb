require "application_system_test_case"

# The Chore Chart in a browser: the Table View's search as you type, and
# setting Last done from a board card's edit dialog.
class ChoreChartSearchAndLastDoneTest < ApplicationSystemTestCase
  include Warden::Test::Helpers

  setup { login_as users(:one), scope: :user }
  teardown { Warden.test_reset! }

  test "the table search narrows the rows as you type, keeping focus and caret" do
    stairs = households(:one).chores.create!(name: "Vacuum stairs", frequency: "weekly")
    visit weekly_chores_url(view: "table", sort: "name")
    assert_selector "tr##{dom_id(chores(:one))}"

    find("input#query").send_keys("VACU")

    assert_no_selector "tr##{dom_id(chores(:one))}"
    assert_selector "tr##{dom_id(stairs)}"
    assert_current_path(/query=VACU/)
    assert_current_path(/sort=name/)
    assert_equal "query", page.evaluate_script("document.activeElement.id")
    assert_equal 4, page.evaluate_script("document.activeElement.selectionStart")
  end

  test "picking Today for Last done in a Coming up card's dialog takes it off Coming up" do
    chore = households(:one).chores.create!(name: "Clean gutters", frequency: "quarterly")
    visit weekly_chores_url
    find("#due_chore_#{chore.id}").click

    within "dialog[open]" do
      find("#chore_last_completed_at[readonly]").click # date_field_controller's Air Datepicker
    end
    find(".air-datepicker-button", text: "Today").click
    within("dialog[open]") { click_on "Save changes" }

    assert_no_selector "#due_chore_#{chore.id}"
    assert_equal Date.parse(page.evaluate_script("new Date().toDateString()")), chore.reload.last_completed_at&.to_date
  end

  private

  def dom_id(record) = ActionView::RecordIdentifier.dom_id(record)
end
