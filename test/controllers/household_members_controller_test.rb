require "test_helper"

class HouseholdMembersControllerTest < ActionDispatch::IntegrationTest
  setup do
    @household_member = household_members(:one)
  end

  test "should get index" do
    get household_members_url
    assert_response :success
  end

  test "should get new" do
    get new_household_member_url
    assert_response :success
  end

  test "should create household_member" do
    assert_difference("HouseholdMember.count") do
      post household_members_url, params: { household_member: { child: @household_member.child, household_id: @household_member.household_id, name: @household_member.name } }
    end

    assert_redirected_to household_member_url(HouseholdMember.last)
  end

  test "should show household_member" do
    get household_member_url(@household_member)
    assert_response :success
  end

  test "should get edit" do
    get edit_household_member_url(@household_member)
    assert_response :success
  end

  test "should update household_member" do
    patch household_member_url(@household_member), params: { household_member: { child: @household_member.child, household_id: @household_member.household_id, name: @household_member.name } }
    assert_redirected_to household_member_url(@household_member)
  end

  test "should destroy household_member" do
    assert_difference("HouseholdMember.count", -1) do
      delete household_member_url(@household_member)
    end

    assert_redirected_to household_members_url
  end

  test "an admin sets and clears a member's own time for to-dos" do
    sign_in users(:one)

    patch household_member_url(@household_member), params: { household_member: { name: "Bob", todo_hours_per_week: "2.5" } }
    assert_redirected_to household_url
    assert_equal 150, @household_member.reload.todo_minutes_per_week

    patch household_member_url(@household_member), params: { household_member: { name: "Bob", todo_hours_per_week: "0" } }
    assert_equal 0, @household_member.reload.todo_minutes_per_week

    patch household_member_url(@household_member), params: { household_member: { name: "Bob", todo_hours_per_week: "" } }
    assert_nil @household_member.reload.todo_minutes_per_week
  end

  test "the owner's own time for to-dos can be set" do
    sign_in users(:one)

    patch household_member_url(household_members(:alice)), params: { household_member: { name: "Alice", todo_hours_per_week: "5" } }
    assert_equal 300, household_members(:alice).reload.todo_minutes_per_week
  end

  test "a new member can be added with their own time for to-dos" do
    sign_in users(:one)

    assert_difference("HouseholdMember.count") do
      post household_members_url, params: { household_member: { name: "Theo", todo_hours_per_week: "0" } }
    end
    assert_redirected_to household_url
    assert_equal 0, HouseholdMember.find_by!(name: "Theo").todo_minutes_per_week
  end

  test "a negative time for to-dos isn't saved" do
    sign_in users(:one)

    patch household_member_url(@household_member), params: { household_member: { name: "Bob", todo_hours_per_week: "-1" } }
    assert_response :unprocessable_entity
    assert_nil @household_member.reload.todo_minutes_per_week
    assert_includes response.body, "Time for to-dos can&#39;t be negative"
  end

  test "more hours than a week has isn't saved" do
    sign_in users(:one)

    %w[169 1e300 1e308].each do |hours|
      patch household_member_url(@household_member), params: { household_member: { name: "Bob", todo_hours_per_week: hours } }
      assert_response :unprocessable_entity
      assert_nil @household_member.reload.todo_minutes_per_week
      assert_includes response.body, "Time for to-dos can&#39;t be more than the hours in a week"
    end
  end

  test "nobody is added with more hours than a week has" do
    sign_in users(:one)

    assert_no_difference("HouseholdMember.count") do
      post household_members_url, params: { household_member: { name: "Theo", todo_hours_per_week: "1e308" } }
    end
    assert_response :unprocessable_entity
    assert_includes response.body, "Time for to-dos can&#39;t be more than the hours in a week"
  end

  test "nobody is added, or invited, with a negative time for to-dos" do
    sign_in users(:one)

    assert_no_difference([ "HouseholdMember.count", "User.count" ]) do
      assert_no_emails do
        post household_members_url, params: { household_member: { name: "Theo", email: "theo@example.com", todo_hours_per_week: "-1" } }
      end
    end
    assert_response :unprocessable_entity
    assert_select "form[action='#{household_members_path}']"
  end

  test "open boards hear about a change to a member's time for to-dos" do
    sign_in users(:one)

    streams = capture_turbo_stream_broadcasts([ households(:one), "todos_gantt" ]) do
      patch household_member_url(@household_member), params: { household_member: { name: "Bob", todo_hours_per_week: "2" } }
    end
    assert_equal %w[todo_budget gantt_chart], streams.map { |stream| stream["target"] }
  end

  test "open boards hear about a new member" do
    household_members(:alice).update!(todo_minutes_per_week: 10)
    households(:one).todos.create!(user: users(:one), title: "Rake", status: "in_progress", estimated_time_to_complete: 30)
    @household_member.update!(todo_minutes_per_week: 0)
    sign_in users(:one)

    streams = capture_turbo_stream_broadcasts([ households(:one), "todos_gantt" ]) do
      post household_members_url, params: { household_member: { name: "Theo" } }
    end
    assert_equal %w[todo_budget gantt_chart], streams.map { |stream| stream["target"] }
    assert_includes streams.first.to_html, "Assign to Theo"
  end

  test "open boards hear once about a removed member" do
    household_members(:alice).update!(todo_minutes_per_week: 10)
    households(:one).todos.create!(user: users(:one), title: "Rake", status: "in_progress", estimated_time_to_complete: 30)
    theo = households(:one).invite_member(name: "Theo")
    sign_in users(:one)

    streams = capture_turbo_stream_broadcasts([ households(:one), "todos_gantt" ]) do
      delete household_member_url(theo)
    end
    assert_redirected_to household_url
    assert_equal %w[todo_budget gantt_chart], streams.map { |stream| stream["target"] }
    assert_includes streams.first.to_html, "Assign to Bob"
    assert_not_includes streams.first.to_html, "Theo"
  end

  test "a login's email that's taken saves none of the member's changes" do
    theo = households(:one).invite_member(name: "Theo")
    sign_in users(:one)

    assert_no_turbo_stream_broadcasts([ households(:one), "todos_gantt" ]) do
      assert_no_difference("User.count") do
        assert_no_emails do
          patch household_member_url(theo), params: { household_member: { name: "Theodore", email: "bob@example.com", todo_hours_per_week: "5" } }
        end
      end
    end
    assert_response :unprocessable_entity
    assert_includes response.body, "Email has already been taken"
    assert_select "input[name='household_member[name]'][value='Theodore']"
    assert_select "input[name='household_member[email]'][value='bob@example.com']"
    assert_select "input[name='household_member[todo_hours_per_week]'][value='5']"

    theo.reload
    assert_equal [ "Theo", nil, nil ], [ theo.name, theo.todo_minutes_per_week, theo.user_id ]
  end

  test "a member's changes are saved along with their new login, and open boards hear once" do
    theo = households(:one).invite_member(name: "Theo")
    sign_in users(:one)

    streams = capture_turbo_stream_broadcasts([ households(:one), "todos_gantt" ]) do
      assert_emails 1 do
        patch household_member_url(theo), params: { household_member: { name: "Theodore", email: "theo@example.com", role: "admin", todo_hours_per_week: "5" } }
      end
    end
    assert_redirected_to household_url
    assert_equal "Theodore can now sign in — we emailed theo@example.com a link to set their password.", flash[:notice]
    assert_equal %w[todo_budget gantt_chart], streams.map { |stream| stream["target"] }

    theo.reload
    assert_equal [ "Theodore", 300, "theo@example.com" ], [ theo.name, theo.todo_minutes_per_week, theo.user.email ]
    assert theo.admin?
  end

  test "a new login isn't made when the member's changes aren't valid" do
    theo = households(:one).invite_member(name: "Theo")
    sign_in users(:one)

    assert_no_difference("User.count") do
      assert_no_emails do
        patch household_member_url(theo), params: { household_member: { name: "Theo", email: "theo@example.com", todo_hours_per_week: "169" } }
      end
    end
    assert_response :unprocessable_entity
    assert_includes response.body, "Time for to-dos can&#39;t be more than the hours in a week"
    assert_select "input[name='household_member[email]'][value='theo@example.com']"
    assert_not theo.reload.login?
  end

  test "the only person in a household isn't asked for their own time, but someone being added is" do
    @household_member.destroy!
    sign_in users(:one)

    get edit_household_member_url(household_members(:alice))
    assert_response :success
    assert_select "input[name='household_member[name]']"
    assert_select "input[name='household_member[todo_hours_per_week]']", count: 0

    get new_household_member_url
    assert_select "input[name='household_member[todo_hours_per_week]']"
  end

  test "limited members can't set anyone's time for to-dos" do
    sign_in users(:two)

    [ @household_member, household_members(:alice) ].each do |member|
      patch household_member_url(member), params: { household_member: { name: member.name, todo_hours_per_week: "9" } }
      assert_redirected_to root_url
      assert_nil member.reload.todo_minutes_per_week
    end
  end

  test "the member form shows the household's time for to-dos as the placeholder" do
    @household_member.household.update!(todo_time_period: "day", minutes_per_day: 30)
    sign_in users(:one)

    get edit_household_member_url(@household_member)
    assert_select "input[name='household_member[todo_hours_per_week]'][placeholder='3.5']:not([value])"

    get new_household_member_url
    assert_select "input[name='household_member[todo_hours_per_week]'][placeholder='3.5']:not([value])"
  end

  test "a member's own time for to-dos is shown only when they have one" do
    @household_member.update!(todo_minutes_per_week: 60)
    sign_in users(:one)

    get household_url
    assert_select "#household_member_#{@household_member.id}", text: %r{1 hour / week for to-dos}
    assert_select "#household_member_#{household_members(:alice).id}", text: /for to-dos/, count: 0

    get household_member_url(@household_member)
    assert_select "span", text: "1 hour / week · 0 done this week"

    get household_member_url(household_members(:alice))
    assert_select "span", text: "0 done this week"
  end
end
