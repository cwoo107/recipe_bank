# When a subscription that's been cancelled (in the Customer Portal) stops —
# it keeps going until then. Copied from Stripe's cancel_at on every sync.
class AddCancelsAtToHouseholds < ActiveRecord::Migration[8.1]
  def change
    add_column :households, :cancels_at, :datetime
  end
end
