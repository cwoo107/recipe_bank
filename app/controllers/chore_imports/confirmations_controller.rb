# The chore import's last step: add everything the preview said it would,
# in one go (ChoreImport#import!), and land back on the Chore Chart.
class ChoreImports::ConfirmationsController < ApplicationController
  before_action :require_household_admin!

  def create
    chore_import = current_household.chore_imports.find(params[:chore_import_id])
    return redirect_to edit_chore_import_path(chore_import) if chore_import.source_file && !chore_import.mapped?

    result = chore_import.import!
    return redirect_to weekly_chores_path(view: "table"), alert: "Those chores have already been imported, or the upload expired." unless result

    # In the app the preview is a screen pushed over the Chore Chart: pop back
    # to the chart (which reloads with the new chores) rather than stack a
    # second chart on top.
    native_recede_or_redirect_to weekly_chores_path(view: "table"), notice: summary(result), status: :see_other
  end

  private

  def summary(result)
    parts = [ "Imported #{helpers.pluralize(result[:created], 'chore')}" ]
    parts << "added #{helpers.pluralize(result[:categories], 'new category')}" if result[:categories].positive?
    parts << "skipped #{result[:skipped]}" if result[:skipped].positive?
    sentence = parts.to_sentence(last_word_connector: " and ", two_words_connector: " and ") + "."
    sentence += " #{helpers.pluralize(result[:warnings], 'chore')} had a value we couldn't use — check them on the chart." if result[:warnings].positive?
    sentence
  end
end
