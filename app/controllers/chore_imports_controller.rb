# Importing chores from a spreadsheet (ChoreImport), in steps:
#   new/create — upload a .csv or .xlsx, or paste a Google Sheets link
#   edit/update — match the file's columns to chore fields
#   show — preview what'll be added and what'll be skipped
# and then ChoreImports::ConfirmationsController adds them.
class ChoreImportsController < ApplicationController
  # Limited members can look but not change chores (see ApplicationController).
  before_action :require_household_admin!
  before_action :set_chore_import, only: %i[show edit update]
  before_action :require_pending_file, only: %i[show edit update]

  # A Google Sheets link is fetched from the server, so a household can only
  # start so many imports an hour.
  rate_limit to: 30, within: 1.hour, only: :create,
             by: -> { current_household.id },
             with: -> { redirect_to new_chore_import_path, alert: "That's a lot of imports at once — please try again in a little while." }

  def new
  end

  def create
    file = params[:file]
    file = nil unless file.is_a?(ActionDispatch::Http::UploadedFile)
    if file.nil? && params[:sheet_url].blank?
      return redirect_to new_chore_import_path, alert: "Choose a file to upload, or paste a Google Sheets link."
    end

    import = ChoreImport.start(household: current_household, user: current_user, file:, sheet_url: (params[:sheet_url] unless file))
    redirect_to edit_chore_import_path(import)
  rescue ChoreImport::Invalid => e
    flash.now[:alert] = e.message
    render :new, status: :unprocessable_entity
  end

  def edit
  end

  def update
    if @chore_import.update_mapping(params.fetch(:mapping, {}).permit(*ChoreImport::FIELDS.keys))
      redirect_to chore_import_path(@chore_import), status: :see_other
    else
      render :edit, status: :unprocessable_entity
    end
  end

  def show
    return redirect_to edit_chore_import_path(@chore_import) unless @chore_import.mapped?

    @rows = @chore_import.rows
    @to_add, @skipped = @rows.partition { |row| !row.skipped? }
  end

  private

  def set_chore_import
    @chore_import = current_household.chore_imports.find(params[:id])
  end

  def require_pending_file
    if @chore_import.imported?
      redirect_to weekly_chores_path(view: "table"), notice: "Those chores have already been imported."
    elsif @chore_import.expired?
      redirect_to new_chore_import_path, alert: "That upload expired before it was imported — please upload it again."
    end
  end
end
