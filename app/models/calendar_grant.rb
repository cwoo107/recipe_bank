# Permission to read someone's calendar, just given on Google's or
# Microsoft's page, waiting to be claimed by the person who gave it.
#
# It's kept apart from CalendarSource because the provider can send people
# back to a browser that isn't signed in here: the iOS / Android app signs in
# to providers in a separate browser sheet. CalendarAuthorizationsController
# saves the grant and puts its token in a cookie, which reaches the app, and
# CalendarConnectionsController claims it as the signed-in user.
class CalendarGrant < ApplicationRecord
  LIFETIME = 10.minutes

  has_secure_token
  encrypts :refresh_token

  validates :provider, inclusion: { in: CalendarSignIn::PROVIDERS.keys }
  validates :external_id, :refresh_token, presence: true

  scope :claimable, -> { where(created_at: LIFETIME.ago..) }
  scope :expired,   -> { where(created_at: ...LIFETIME.ago) }

  # Raises RecordInvalid when the sign-in didn't come with lasting access to
  # the calendar.
  def self.create_from_omniauth!(auth)
    expired.delete_all

    create!(provider: CalendarSignIn.provider_for(auth.provider), external_id: auth.uid, email: auth.info.email,
            refresh_token: (auth.credentials.refresh_token if calendar_allowed?(auth)))
  end

  # Google lets people untick the calendar permission and carry on.
  def self.calendar_allowed?(auth)
    auth.provider.to_s != "google_calendar" ||
      auth.credentials.scope.to_s.split.include?(CalendarSignIn::GOOGLE_SCOPE)
  end
  private_class_method :calendar_allowed?

  # Adds the calendar to the user's household, or signs it in again if it's
  # already there. A grant can only be used once.
  def connect!(user)
    source = transaction do
      destroy!
      user.household.calendar_sources.find_or_initialize_by(provider:, external_id:).tap do |calendar|
        calendar.sign_in_with(self, user:)
      end
    end
    CalendarSyncJob.perform_later(source.id)
    source
  end
end
