# The household's Homemaker Mission Statement, written or changed right on
# "Plan your week"'s first step (plan_week/_mission_step). Settings saves it
# with the rest of the household form (HouseholdsController).
class MissionStatementsController < ApplicationController
  before_action :require_household_admin!

  def update
    if current_household.update(mission_statement_params)
      redirect_back_or_to household_path(anchor: "mission_statement"), notice: "Mission statement saved.", status: :see_other
    else
      redirect_back_or_to household_path(anchor: "mission_statement"),
                          alert: current_household.errors.full_messages.to_sentence, status: :see_other
    end
  end

  private

  def mission_statement_params
    params.expect(household: [ :mission_statement ])
  end
end
