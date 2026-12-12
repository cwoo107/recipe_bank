# When the household's next payment was due before referral free months
# pushed it back — shown crossed out next to the new date in Plan & billing.
# Set when free months move a payment (StripeBilling), cleared once a
# payment goes through.
class AddRenewsBeforeReferralsAtToHouseholds < ActiveRecord::Migration[8.1]
  def change
    add_column :households, :renews_before_referrals_at, :datetime
  end
end
