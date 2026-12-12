# The app-wide AI limits (AiLimit): a single row, created the first time an
# admin sets one. No row means no limits.
class CreateAiLimits < ActiveRecord::Migration[8.1]
  def change
    create_table :ai_limits do |t|
      t.bigint :default_household_allowance_micros # per household, per month; nil = unlimited
      t.bigint :monthly_ceiling_micros             # across all households; nil = none
      t.timestamps
    end
  end
end
