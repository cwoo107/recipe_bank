# A message sent through the Help & support form (/support), from anyone —
# signed in or not. Saving one emails it to the support inbox
# (SupportMailer#new_request), with Reply-To set to the sender so answering
# is just replying; staff work through them in the admin inbox
# (Admin::SupportRequestsController) and mark them resolved there.
#
# Deleting the sender's account or household keeps the request but detaches
# it (the foreign keys nullify): it's correspondence, like the email copy in
# the inbox, and the privacy policy says so.
class SupportRequest < ApplicationRecord
  # The form's choices, in order. The keys are what's stored.
  TOPICS = {
    "help"    => "I need help with something",
    "billing" => "Billing or my subscription",
    "bug"     => "Report a bug",
    "feature" => "Request a feature",
    "other"   => "Something else"
  }.freeze

  # What the inbox email's subject starts with, e.g. "[Bug] Can't save a recipe".
  SUBJECT_PREFIXES = {
    "help"    => "Help",
    "billing" => "Billing",
    "bug"     => "Bug",
    "feature" => "Feature request",
    "other"   => "Other"
  }.freeze

  SOURCES = %w[web native].freeze

  SUBJECT_MAX_LENGTH    = 150
  MESSAGE_MIN_LENGTH    = 10
  MESSAGE_MAX_LENGTH    = 5000
  BUG_DETAIL_MAX_LENGTH = 2000
  EMAIL_MAX_LENGTH      = 254
  PAGE_PATH_MAX_LENGTH  = 500
  USER_AGENT_MAX_LENGTH = 500

  belongs_to :user, optional: true
  belongs_to :household, optional: true
  belongs_to :resolved_by, class_name: "User", optional: true

  normalizes :email, with: ->(email) { email.strip.downcase }
  # The subject goes into a mail header: no line breaks or other control
  # characters, ever.
  normalizes :subject, with: ->(subject) { subject.gsub(/[[:cntrl:]]+/, " ").squish }
  normalizes :message, :what_they_were_doing, :what_they_expected, with: ->(text) { text.strip.presence }
  normalizes :page_path, with: ->(path) { safe_path(path) }
  normalizes :user_agent, with: ->(agent) { agent.gsub(/[[:cntrl:]]+/, " ").squish.truncate(USER_AGENT_MAX_LENGTH).presence }

  # The bug prompts are only asked for bugs (they're always in the form, so
  # it works without JavaScript) — anything typed there for another topic is
  # dropped.
  before_validation :drop_bug_details, unless: :bug?

  validates :topic, inclusion: { in: TOPICS.keys, message: "needs choosing" }
  validates :email, presence: true, length: { maximum: EMAIL_MAX_LENGTH },
                    format: { with: URI::MailTo::EMAIL_REGEXP, allow_blank: true }
  validates :subject, presence: true, length: { maximum: SUBJECT_MAX_LENGTH }
  validates :message, presence: true, length: { minimum: MESSAGE_MIN_LENGTH, maximum: MESSAGE_MAX_LENGTH }
  validates :what_they_were_doing, :what_they_expected, length: { maximum: BUG_DETAIL_MAX_LENGTH }
  validates :source, inclusion: { in: SOURCES }

  scope :newest_first, -> { order(created_at: :desc, id: :desc) }
  scope :unresolved,   -> { where(resolved_at: nil) }
  scope :resolved,     -> { where.not(resolved_at: nil) }

  # A same-site path (e.g. "/meals") from a Referer header, or nil for
  # anything else — other sites, and the support page itself.
  def self.path_from_referer(referer, host:)
    uri = URI.parse(referer.to_s)
    return unless uri.host == host

    path = safe_path(uri.path)
    path unless path&.start_with?("/support")
  rescue URI::InvalidURIError
    nil
  end

  # Only an absolute path on this site ("/meals", not "//evil.example" or a
  # full URL), without control characters.
  def self.safe_path(path)
    path = path.to_s.gsub(/[[:cntrl:]]/, "")
    path.truncate(PAGE_PATH_MAX_LENGTH, omission: "") if path.start_with?("/") && !path.start_with?("//")
  end

  def topic_label = TOPICS[topic]
  def bug? = topic == "bug"
  def resolved? = resolved_at.present?
  def source_label = source == "native" ? "The app" : "The website"

  def mail_subject
    "[#{SUBJECT_PREFIXES.fetch(topic)}] #{subject}"
  end

  def resolve!(by:)
    update!(resolved_at: Time.current, resolved_by: by) unless resolved?
  end

  def reopen!
    update!(resolved_at: nil, resolved_by: nil)
  end

  private

  def drop_bug_details
    self.what_they_were_doing = nil
    self.what_they_expected = nil
  end
end
