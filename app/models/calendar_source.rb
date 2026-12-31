class CalendarSource < ApplicationRecord
  acts_as_list scope: :household

  PROVIDERS = %w[google apple outlook ical].freeze

  COLORS = {
    "olive"      => { bg: "bg-olive-500",      ring: "ring-olive-600/30",      text: "text-olive-800",      dot: "bg-olive-500"      },
    "seafoam"    => { bg: "bg-seafoam-400",     ring: "ring-seafoam-600/30",    text: "text-seafoam-800",    dot: "bg-seafoam-500"    },
    "honey"      => { bg: "bg-honey-400",       ring: "ring-honey-600/30",      text: "text-honey-800",      dot: "bg-honey-500"      },
    "mist"       => { bg: "bg-mist-400",        ring: "ring-mist-600/30",       text: "text-mist-800",       dot: "bg-mist-500"       },
    "mauve"      => { bg: "bg-mauve-400",       ring: "ring-mauve-600/30",      text: "text-mauve-800",      dot: "bg-mauve-500"      },
    "dusty-rose" => { bg: "bg-dusty-rose-400",  ring: "ring-dusty-rose-600/30", text: "text-dusty-rose-800", dot: "bg-dusty-rose-500" }
  }.freeze

  belongs_to :user
  belongs_to :household

  # Secret iCal addresses work like passwords (anyone with the link sees the
  # calendar), so they're encrypted at rest — as are the tokens of the ones
  # connected by signing in.
  encrypts :ical_url, :access_token, :refresh_token
  has_many :calendar_events, dependent: :destroy

  validates :name,     presence: true, length: { maximum: 100 }
  validates :provider, presence: true, inclusion: { in: PROVIDERS }
  validates :color,    presence: true, inclusion: { in: COLORS.keys }
  # Calendars are read through the account they were signed in with (Google
  # and Microsoft, see CalendarAccount), or else from an iCal/ICS link.
  validates :ical_url, presence: true, unless: :signed_in?

  # CalendarGrant#connect! queues the sync for calendars signed in to.
  after_create :enqueue_sync, if: -> { ical_url.present? }
  after_update :enqueue_sync, if: -> { ical_url.present? && saved_change_to_ical_url? }

  scope :visible,  -> { where(visible: true) }
  scope :ordered,  -> { order(:position) }

  def color_classes
    COLORS.fetch(color, COLORS["olive"])
  end

  # Connected by signing in to Google or Microsoft, rather than with a link.
  def signed_in?
    refresh_token.present?
  end

  def syncable?
    signed_in? || ical_url.present?
  end

  # Connects this calendar with a CalendarGrant — a new calendar, or one
  # whose permission ran out.
  def sign_in_with(grant, user:)
    if new_record?
      self.user  = user
      self.name  = grant.email.presence&.truncate(100) || provider_label
      self.color = (COLORS.keys - household.calendar_sources.pluck(:color)).first || COLORS.keys.first
    end
    update!(refresh_token: grant.refresh_token, access_token: nil, token_expires_at: nil, last_sync_error: nil)
  end

  def account = CalendarAccount.for(self)

  # Anything from `since` on that a sync no longer found was deleted (or moved
  # out of range) in the calendar itself. Events added in the app have no
  # external_uid and are never touched.
  def remove_events_missing_from(external_uids, since:)
    calendar_events.where.not(external_uid: nil)
                   .where.not(external_uid: external_uids)
                   .where(ends_at: since..)
                   .destroy_all
  end

  def provider_label
    { "google" => "Google Calendar", "apple" => "Apple Calendar",
      "outlook" => "Outlook / Microsoft 365", "ical" => "iCal / WebCal Feed" }[provider]
  end

  def provider_icon
    { "google" => "google", "apple" => "apple", "outlook" => "microsoft", "ical" => "calendar" }[provider]
  end

  private

  def enqueue_sync
    CalendarSyncJob.perform_later(id)
  end
end