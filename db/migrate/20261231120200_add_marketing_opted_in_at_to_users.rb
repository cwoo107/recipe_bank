class AddMarketingOptedInAtToUsers < ActiveRecord::Migration[8.1]
  def change
    # When they ticked "send me news and tips" (User::MarketingOptIn); null means they haven't.
    add_column :users, :marketing_opted_in_at, :datetime
  end
end
