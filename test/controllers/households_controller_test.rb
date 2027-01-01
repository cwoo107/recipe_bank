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

  test "the owner sets the time for to-dos per person" do
    sign_in users(:one)

    patch household_path, params: { household: { todo_time_period: "week", todo_hours_per_week: "3" } }
    assert_redirected_to household_path
    assert_equal 180, @household.reload.todo_minutes_per_person

    get household_path
    assert_select "label[for=household_todo_hours_per_week]", text: "Time for to-dos per person"
    assert_select "input[name='household[todo_hours_per_week]'][value='3']"
  end

  test "open boards hear about a change to the time for to-dos per person" do
    sign_in users(:one)

    streams = capture_turbo_stream_broadcasts([ @household, "todos_gantt" ]) do
      patch household_path, params: { household: { todo_time_period: "week", todo_hours_per_week: "3" } }
    end
    assert_equal %w[todo_budget gantt_chart], streams.map { |stream| stream["target"] }
  end

  test "more hours per person than a week has isn't saved" do
    sign_in users(:one)

    %w[169 1e300 1e308].each do |hours|
      assert_no_changes -> { @household.reload.todo_minutes_per_week } do
        patch household_path, params: { household: { todo_time_period: "week", todo_hours_per_week: hours } }
      end
      assert_response :unprocessable_entity
      assert_includes response.body, "Time for to-dos can&#39;t be more than the hours in a week"
    end
  end

  test "a household with an older, larger time for to-dos can still change other settings" do
    @household.update_columns(todo_minutes_per_week: 200 * 60)
    sign_in users(:one)

    patch household_path, params: { household: { family_name: "The Does", todo_hours_per_week: "200" } }
    assert_redirected_to household_path
    assert_equal "The Does", @household.reload.family_name
  end

  test "limited members see the time for to-dos per person" do
    @household.update!(todo_time_period: "week", todo_minutes_per_week: 180)
    sign_in users(:two)

    get household_path
    assert_select "dt:contains('Time for to-dos per person') + dd", text: "3h / week"
  end
end
