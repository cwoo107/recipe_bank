require "test_helper"

class UserTest < ActiveSupport::TestCase
  test "provisions an owned household on creation" do
    user = User.create!(email: "new.person@example.com", password: "password123")

    assert user.household.present?
    assert user.household_owner?
    assert_equal "New.Person's Household", user.household.family_name
  end

  test "does not provision a second household for a sub-user created via invite_member" do
    household = households(:one)
    member = household.invite_member(name: "Dana", email: "dana@example.com")

    refute member.user.household_owner?
    assert_equal household, member.user.household
  end

  test "isn't opted into marketing emails unless asked" do
    user = User.create!(email: "new.person@example.com", password: "password123")

    assert_not user.marketing_opt_in?
    assert_not_includes User.marketing_opted_in, user
  end

  test "opting into marketing emails records when, and opting out clears it" do
    user = users(:one)

    freeze_time do
      user.update!(marketing_opt_in: "1")
      assert user.marketing_opt_in?
      assert_equal Time.current, user.marketing_opted_in_at
      assert_includes User.marketing_opted_in, user
    end

    user.update!(marketing_opt_in: "0")
    assert_not user.marketing_opt_in?
    assert_nil user.marketing_opted_in_at
  end

  test "opting in again keeps the original time" do
    user = users(:one)
    user.update!(marketing_opted_in_at: 3.days.ago)

    assert_no_changes -> { user.reload.marketing_opted_in_at } do
      user.update!(marketing_opt_in: "1")
    end
  end
end
