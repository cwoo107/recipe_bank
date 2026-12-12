class AddMissionStatementToHouseholds < ActiveRecord::Migration[8.1]
  def change
    add_column :households, :mission_statement, :text
  end
end
