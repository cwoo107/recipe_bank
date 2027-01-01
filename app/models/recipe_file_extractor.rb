# app/models/recipe_file_extractor.rb
#
# Reads a recipe out of an uploaded photo or PDF with Claude Haiku (the
# official SDK), getting back JSON in RECIPE_SCHEMA (structured outputs).

class RecipeFileExtractor
  MODEL = 'claude-haiku-5-5'

  RECIPE_SCHEMA = {
    type: 'object',
    properties: {
      title:       { type: 'string' },
      description: { anyOf: [ { type: 'string' }, { type: 'null' } ] },
      servings:    { anyOf: [ { type: 'integer' }, { type: 'null' } ] },
      ingredients: { type: 'array', items: { type: 'string' } },
      steps:       { type: 'array', items: { type: 'string' } }
    },
    required: %w[title description servings ingredients steps],
    additionalProperties: false
  }.freeze

  include ClaudeFileContent

  # budget: whose AI allowance the call comes out of (AiBudget).
  def initialize(file, budget:)
    @file = file
    @content_type = file.content_type
    @budget = budget
  end

  def extract
    raise "Unsupported file type: #{@content_type}" unless SUPPORTED_TYPES.include?(@content_type)

    response = call_claude
    parse_response(response)
  end

  private

  # The JSON text of Claude's answer. Raises (the import shows it as failed)
  # when there isn't one — an API error, a refusal, or a reply cut short.
  def call_claude
    response = @budget.spend(feature: :recipe_import, model: MODEL) do
      Anthropic::Client.new(timeout: 120).messages.create(
        model:         MODEL,
        max_tokens:    16_000,
        output_config: { effort: :medium, format_: { type: :json_schema, schema: RECIPE_SCHEMA } },
        messages:      [
          {
            role:    "user",
            content: [
              source_block,
              { type: "text", text: extraction_prompt }
            ]
          }
        ]
      )
    end

    # Why it stopped is for the log; the user is told what to try next.
    unless response.stop_reason == :end_turn
      Rails.logger.warn "#{self.class.name}: no usable answer from Claude (stop_reason #{response.stop_reason}#{" — #{response.stop_details&.category}" if response.stop_reason == :refusal})"
      raise unreadable_message
    end

    # The answer is the text block — Haiku can put thinking blocks first.
    response.content.find { |block| block.type == :text }&.text
  rescue Anthropic::Errors::APIStatusError, Anthropic::Errors::APIConnectionError => e
    raise ClaudeUnavailableError.from(e)
  end

  # What Claude reads the recipe from (RecipePageExtractor's is a page's text).
  def source_block = file_content_block

  def source_name = "file"

  def unreadable_message
    "We couldn't read a recipe from that file. Please try again, or try a clearer photo or PDF."
  end

  def extraction_prompt
    <<~PROMPT
      Extract the recipe from this #{source_name}: its title, description, servings,
      ingredients and steps.

      Rules:
      - ingredients: keep the original text including quantities and units (e.g. "2 cups all-purpose flour")
      - steps: each step as a complete sentence, numbered steps without the number
      - servings: extract as an integer if present, otherwise null
      - description: one sentence summary if not provided in the recipe, otherwise null
    PROMPT
  end

  # The schema fixes the shape of the answer, not that it's usable: a recipe
  # can't serve 0 (nil gets the importer's default), and a blank line isn't an
  # ingredient or a step.
  def parse_response(text)
    data = JSON.parse(text.to_s)
    servings = data['servings'].to_i

    {
      title:       data['title'],
      description: data['description'],
      servings:    (servings if servings.positive?),
      ingredients: filled_in(data['ingredients']),
      steps:       filled_in(data['steps']),
      image_url:   nil
    }
  rescue JSON::ParserError => e
    raise "Failed to parse Claude response: #{e.message}\nResponse: #{text&.truncate(500)}"
  end

  def filled_in(lines) = Array(lines).map { |line| line.to_s.strip }.reject(&:empty?)
end