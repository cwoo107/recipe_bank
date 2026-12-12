class CreateSupportRequests < ActiveRecord::Migration[8.1]
  def change
    create_table :support_requests do |t|
      # Who sent it, when signed in. Kept (detached) if the account or
      # household is deleted — the email column still says who to reply to.
      t.references :user, foreign_key: { on_delete: :nullify }
      t.references :household, foreign_key: { on_delete: :nullify }

      t.string :email, null: false
      t.string :topic, null: false
      t.string :subject, null: false
      t.text :message, null: false
      t.text :what_they_were_doing
      t.text :what_they_expected

      t.string :page_path
      t.string :user_agent
      t.string :source, null: false, default: "web"

      t.datetime :resolved_at
      t.references :resolved_by, foreign_key: { to_table: :users, on_delete: :nullify }

      t.timestamps
    end

    # The admin inbox: open (or resolved) requests, newest first.
    add_index :support_requests, %i[resolved_at created_at]
  end
end
