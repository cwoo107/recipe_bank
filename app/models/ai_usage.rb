# The AI ledger: one row per Claude API response, written by AiBudget#spend
# (never directly). Tokens are as the response reported them; cost_micros
# is an estimate (AiPriceList) in millionths of a US dollar — an integer, so
# sums are exact, and fine enough that a small Haiku call (a few hundred
# micro-dollars) isn't rounded to nothing. Nil when the model isn't priced.
#
# Months are calendar months in UTC (AiUsage.month), whatever the
# household's time zone, so every limit resets at the same moment.
#
# Rows outlive their household and user (the foreign keys nullify): they
# hold nothing about them but the link, and are kept for cost accounting.
class AiUsage < ApplicationRecord
  # What the call was for. Adding a feature is adding its key here.
  FEATURES = %w[
    recipe_import
    receipt_scan
    ingredient_enrichment
  ].freeze

  belongs_to :household, optional: true
  belongs_to :user, optional: true

  validates :feature, inclusion: { in: FEATURES }
  validates :model, presence: true

  scope :in_month, ->(month) { where(created_at: month) }

  # The calendar month (UTC) containing `time`, as a range for created_at.
  def self.month(time = Time.current)
    start = time.utc.beginning_of_month
    start...start.next_month
  end

  def self.cost_micros = sum(:cost_micros)

  # Records one response's usage. `usage` is the response's usage object
  # (Anthropic::Usage, or anything with the same readers).
  def self.record!(household:, user:, feature:, model:, usage:)
    tokens = {
      input_tokens:                usage.input_tokens.to_i,
      output_tokens:               usage.output_tokens.to_i,
      cache_read_input_tokens:     usage.try(:cache_read_input_tokens).to_i,
      cache_creation_input_tokens: usage.try(:cache_creation_input_tokens).to_i
    }

    create!(household:, user:, feature: feature.to_s, model: model.to_s,
            cost_micros: AiPriceList.cost_micros(model:, **tokens), **tokens)
  end
end
