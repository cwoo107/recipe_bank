# A household's own monthly AI allowance, overriding the default (AiLimit).
# Neither set: the default applies.
class AddAiAllowanceToHouseholds < ActiveRecord::Migration[8.1]
  def change
    add_column :households, :ai_allowance_micros, :bigint
    add_column :households, :ai_allowance_unlimited, :boolean, null: false, default: false
  end
end
