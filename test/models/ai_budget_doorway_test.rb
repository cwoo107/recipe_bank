require "test_helper"

# Every Claude API call goes through AiBudget#spend, so none escapes the
# monthly limits or the ledger. By convention the call is the first line
# inside the #spend block:
#
#   response = budget.spend(feature: :recipe_import, model: MODEL) do
#     client.messages.create(...)
#   end
class AiBudgetDoorwayTest < ActiveSupport::TestCase
  CALL = /\bmessages\s*\.\s*(create|stream|parse|batches|count_tokens)\b|\.beta\s*\.\s*messages\b/

  test "no Claude call in app/ or lib/ bypasses AiBudget#spend" do
    files = Dir[Rails.root.join("{app,lib}/**/*.{rb,rake,erb}")]
    calls = 0

    bypasses = files.flat_map do |path|
      lines = File.readlines(path)
      lines.each_index.filter_map do |index|
        next unless lines[index].match?(CALL) && !lines[index].lstrip.start_with?("#")

        calls += 1
        previous = lines[0...index].reverse.find { |line| line.strip.present? }.to_s
        "#{Pathname(path).relative_path_from(Rails.root)}:#{index + 1}" unless previous.include?(".spend(")
      end
    end

    assert_operator calls, :>=, 3, "expected to find the app's Claude calls — has the pattern gone stale?"
    assert_empty bypasses, "Claude calls outside AiBudget#spend (make the call the first line of a spend block):\n#{bypasses.join("\n")}"
  end
end
