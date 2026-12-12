require "test_helper"

class HouseholdsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @household = households(:one)
  end

  test "should get index" do
    get households_url
    assert_response :success
  end

  test "should get new" do
    get new_household_url
    assert_response :success
  end

  test "should create household" do
    assert_difference("Household.count") do
      post households_url, params: { household: { family_name: @household.family_name } }
    end

    assert_redirected_to household_url(Household.last)
  end

  test "should show household" do
    get household_url(@household)
    assert_response :success
  end

  test "the household page puts members and settings in the main column and billing in the sidebar" do
    sign_in users(:one) # the owner

    get household_path
    assert_response :success
    assert_select "div.lg\\:col-span-2" do
      assert_select "turbo-frame#household_members"
      assert_select "#household_settings"
    end
    assert_select "aside" do
      assert_select "#billing"
      assert_select "#recipe_export"
      assert_select "#household_settings", count: 0
    end
  end

  test "a locked household page stacks billing and the export without the sidebar" do
    @household.update!(trial_ends_at: 1.day.ago)
    sign_in users(:one)

    get household_path
    assert_response :success
    assert_select "#billing"
    assert_select "#recipe_export"
    assert_select "#household_settings", count: 0
    assert_select "aside", count: 0
  end

  test "should get edit" do
    get edit_household_url(@household)
    assert_response :success
  end

  test "should update household" do
    patch household_url(@household), params: { household: { family_name: @household.family_name } }
    assert_redirected_to household_url(@household)
  end

  test "should destroy household" do
    assert_difference("Household.count", -1) do
      delete household_url(@household)
    end

    assert_redirected_to households_url
  end
end
