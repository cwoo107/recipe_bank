# The Chore Chart's Export: every chore in the household as a CSV or Excel
# file (ChoreSheet), made on the fly and never saved. ?blank=1 gives just
# the header row — the import's template. Read-only, so every household
# member can download it, as they can print the chart.
class ChoreExportsController < ApplicationController
  def show
    sheet = params[:blank].present? ? ChoreSheet.blank : ChoreSheet.from_chores(current_household.chores)
    name  = params[:blank].present? ? "chore-import-template" : "chores-#{Date.current.iso8601}"

    respond_to do |format|
      format.csv  { send_data sheet.to_csv, filename: "#{name}.csv", type: "text/csv; charset=utf-8" }
      format.xlsx { send_data sheet.to_xlsx, filename: "#{name}.xlsx", type: Mime[:xlsx] }
    end
  end
end
