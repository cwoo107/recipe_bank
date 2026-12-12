require "test_helper"

class HouseholdTest < ActiveSupport::TestCase
  test "users includes the owner and logged-in members" do
    household = households(:one)
    assert_includes household.users, users(:one) # alice, owner
    assert_includes household.users, users(:two) # bob, member
  end

  test "member? is true for the owner and members, false for outsiders" do
    household = households(:one)
    assert household.member?(users(:one))
    assert household.member?(users(:two))
    refute household.member?(users(:three))
  end

  test "destroying a household destroys its planning data" do
    household = households(:one)
    meal = meals(:one)
    assert_equal household, meal.household

    assert_difference("Meal.count", -1) do
      household.destroy!
    end
  end

  test "default_family_name_for derives a name from the email" do
    user = User.new(email: "jane.doe@example.com")
    assert_equal "Jane.Doe's Household", Household.default_family_name_for(user)
  end

  test "a new household starts with the default tags" do
    household = Household.create!(owner: User.create!(email: "newtags@example.com", password: "password123", skip_household_provisioning: true),
                                  family_name: "Newtags")

    assert_equal Tag::DEFAULTS.map(&:first).sort, household.tags.pluck(:tag).sort
  end

  test "seeding the default tags skips ones the household already has, by name" do
    household = households(:one)
    household.tags.create!(tag: "breakfast", color: "#000000")

    household.seed_default_tags!
    household.seed_default_tags!

    assert_equal 1, household.tags.where("LOWER(tag) = ?", "breakfast").count
    assert_equal Tag::DEFAULTS.size + 1, household.tags.count # + the fixture's Weeknight
  end

  # ── Homemaker Mission Statement ──

  test "the mission statement is stripped, and a blank one is stored as nil" do
    household = households(:one)

    household.update!(mission_statement: "  To serve and nourish the people in my home.  \n")
    assert_equal "To serve and nourish the people in my home.", household.reload.mission_statement

    household.update!(mission_statement: "   ")
    assert_nil household.reload.mission_statement
  end

  test "the mission statement has a maximum length" do
    household = households(:one)

    household.mission_statement = "a" * Household::MISSION_STATEMENT_MAX_LENGTH
    assert household.valid?

    household.mission_statement = "a" * (Household::MISSION_STATEMENT_MAX_LENGTH + 1)
    assert_not household.valid?
    assert household.errors.of_kind?(:mission_statement, :too_long)
  end
end
