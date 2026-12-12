# Plays the Claude API (Anthropic::Client) for tests, with responses that
# carry usage like the real ones, so metering (AiBudget) can be checked
# without anything leaving the machine.
module FakeClaude
  Usage    = Struct.new(:input_tokens, :output_tokens, :cache_read_input_tokens, :cache_creation_input_tokens, keyword_init: true)
  Block    = Struct.new(:type, :text, keyword_init: true)
  Response = Struct.new(:model, :stop_reason, :stop_details, :content, :usage, keyword_init: true)

  # A finished answer whose text is `answer` as JSON. 10,000 tokens in and
  # 1,000 out on Haiku 5.5 is 1,000 + 500 = 1,500 micro-dollars.
  def self.response(answer, model: "claude-haiku-5-5", input: 10_000, output: 1_000, cache_read: nil, cache_creation: nil)
    Response.new(model:, stop_reason: :end_turn, stop_details: nil,
                 content: [ Block.new(type: :text, text: answer.to_json) ],
                 usage: Usage.new(input_tokens: input, output_tokens: output,
                                  cache_read_input_tokens: cache_read, cache_creation_input_tokens: cache_creation))
  end

  # Answers each messages.create with the next response (the last one
  # repeats), recording the requests.
  class Client
    attr_reader :requests

    def initialize(*responses)
      @responses = responses
      @requests = []
    end

    def messages = self

    def create(**params)
      @requests << params
      @responses.size > 1 ? @responses.shift : @responses.first
    end
  end
end
