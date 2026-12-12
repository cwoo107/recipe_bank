# The AI ledger: one row per Claude API response (AiUsage, written by
# AiBudget#spend). Kept when a household or user is deleted, detached from
# them, for cost accounting.
class CreateAiUsages < ActiveRecord::Migration[8.1]
  def change
    create_table :ai_usages do |t|
      t.references :household, foreign_key: { on_delete: :nullify }, index: false
      t.references :user, foreign_key: { on_delete: :nullify }
      t.string :feature, null: false
      t.string :model, null: false
      t.integer :input_tokens, null: false, default: 0
      t.integer :output_tokens, null: false, default: 0
      t.integer :cache_read_input_tokens, null: false, default: 0
      t.integer :cache_creation_input_tokens, null: false, default: 0
      t.bigint :cost_micros # estimated, in millionths of a dollar; nil for an unpriced model
      t.datetime :created_at, null: false
    end

    # "This household, this month" (and the household foreign key), and
    # "everything, this month".
    add_index :ai_usages, %i[household_id created_at]
    add_index :ai_usages, :created_at
  end
end
