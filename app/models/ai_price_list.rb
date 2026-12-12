# Claude list prices, and what a response's tokens cost at them — the
# estimate on each AiUsage. Estimates, not billing data: batch discounts,
# fast mode, data residency and the like aren't accounted for.
#
# Prices are US dollars per million tokens, from the claude-api skill's
# model table (cached 2026-11-03; read 2026-12-12), first-party API rates.
# Where it gives no explicit cache price, cache reads are 0.1x the input
# price and cache writes 1.25x (the 5-minute rate — the app doesn't use the
# 1-hour cache), per the same reference's caching notes.
#
# Claude Haiku 5.5 costs more once the prompt (input plus cache tokens)
# passes 100K tokens; the whole request is priced at the higher rate.
module AiPriceList
  CACHE_READ_MULTIPLIER  = 0.1r
  CACHE_WRITE_MULTIPLIER = 1.25r

  PRICES = {
    "claude-haiku-5-5"  => { input: "0.10", output: "0.50", long_context: { above: 100_000, input: "0.50", output: "2.50" } },
    "claude-haiku-4-5"  => { input: "1.00", output: "5.00" },
    "claude-sonnet-5-5" => { input: "2.00", output: "10.00", cache_read: "0.10" },
    "claude-sonnet-5"   => { input: "2.00", output: "10.00" },
    "claude-sonnet-4-6" => { input: "3.00", output: "15.00" },
    "claude-opus-5-5"   => { input: "4.00", output: "20.00", cache_read: "0.20" },
    "claude-opus-5"     => { input: "5.00", output: "25.00" }
  }.freeze

  module_function

  def priced?(model) = PRICES.key?(model.to_s)

  # Estimated cost in micro-dollars (rounded to the nearest), or nil — with
  # a warning in the log — for a model that isn't listed.
  def cost_micros(model:, input_tokens: 0, output_tokens: 0, cache_read_input_tokens: 0, cache_creation_input_tokens: 0)
    price = PRICES[model.to_s]
    unless price
      Rails.logger.warn "AiPriceList: no price for model #{model.inspect}; usage recorded without a cost"
      return nil
    end

    prompt_tokens = input_tokens + cache_read_input_tokens + cache_creation_input_tokens
    long = price[:long_context]
    rates = long && prompt_tokens > long[:above] ? long : price

    input_rate = rates[:input].to_r
    cache_read_rate = rates[:cache_read]&.to_r || input_rate * CACHE_READ_MULTIPLIER

    # Dollars per million tokens is micro-dollars per token.
    (input_tokens * input_rate +
     output_tokens * rates[:output].to_r +
     cache_read_input_tokens * cache_read_rate +
     cache_creation_input_tokens * input_rate * CACHE_WRITE_MULTIPLIER).round
  end
end
