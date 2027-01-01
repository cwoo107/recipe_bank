class User < ApplicationRecord
  include HouseholdAccountable
  devise :database_authenticatable, :registerable,
         :recoverable, :rememberable, :validatable,
         :omniauthable, omniauth_providers: Identity::PROVIDERS.map(&:to_sym)
  include User::AccountDeletion # after devise, to override active_for_authentication?
  include User::SocialSignIn
  include User::MarketingOptIn

  has_many :recipes,            dependent: :destroy
  # Tags belong to the household (Tag) — this is just the ones they made,
  # which stay with the household when the login goes.
  has_many :created_tags, class_name: "Tag", dependent: :nullify
  has_many :recipe_import_jobs, dependent: :destroy
  has_many :receipt_scans,      dependent: :destroy
  has_many :chore_imports,      dependent: :delete_all
  has_many :collections,        dependent: :destroy
  has_many :created_ingredients, class_name: 'Ingredient',
                                  foreign_key: :created_by_id,
                                  dependent: :nullify

  # Household owns these now (see Household#meals etc. below) — removing a
  # household member must not wipe shared data they created, so no
  # dependent: :destroy here. Kept for "created by me" style queries.
  has_many :meals
  has_many :todos
  has_many :grocery_lists
  has_many :calendar_sources
  has_many :calendar_events

  has_many :user_favorites, dependent: :destroy
  has_many :favorited_recipes, through: :user_favorites, source: :recipe

  # Sub-users created via Household#invite_member get a membership instead
  # (set right after this record saves) — skip provisioning an owned
  # household for them.
  attribute :skip_household_provisioning, :boolean, default: false

  # Collected on the sign-up form so a new owner can name their household
  # instead of getting the generic default. Not a column — never persisted.
  attribute :household_family_name, :string

  # Light, dark, or "system" (follow the device's setting). Light is the
  # default. See ApplicationController#current_theme.
  THEMES = %w[light dark system].freeze
  validates :theme, inclusion: { in: THEMES }

  after_create :provision_household, unless: :skip_household_provisioning
  before_update :mark_first_password_set, if: -> { awaiting_first_password? && will_save_change_to_encrypted_password? }

  # Invites a new household sub-user: like a password reset, but with a
  # welcome email (HouseholdMailer#invitation) instead of "someone asked to
  # change your password".
  def send_household_invitation(household:)
    token = set_reset_password_token
    HouseholdMailer.invitation(self, token, household:).deliver_now
  end

  def favorited?(recipe)
    user_favorites.exists?(recipe: recipe)
  end

  # Devise's "your password was changed" alert — but not for an invited
  # member choosing their first password (they never had one to change).
  def send_password_change_notification?
    super && !saved_change_to_awaiting_first_password?
  end

  private

  def mark_first_password_set
    self.awaiting_first_password = false
  end

  # Every user needs a household to use the household-scoped planning
  # features. Sub-users created via Household#invite_member already get a
  # membership (not an owned household), so this is a no-op for them.
  def provision_household
    return if household.present?

    create_owned_household!(family_name: household_family_name.presence || Household.default_family_name_for(self))
  end
end
