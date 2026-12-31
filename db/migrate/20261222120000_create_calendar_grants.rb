class CreateCalendarGrants < ActiveRecord::Migration[8.1]
  def change
    create_table :calendar_grants do |t|
      t.string :token, null: false, index: { unique: true }
      t.string :provider, null: false
      t.string :external_id, null: false
      t.string :email
      t.string :refresh_token, null: false

      t.timestamps
    end
  end
end
