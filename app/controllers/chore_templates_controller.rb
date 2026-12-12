class ChoreTemplatesController < ApplicationController
  # Limited members can browse the library but not add to the chart (see ApplicationController).
  before_action :require_household_admin!, only: :add

  def index
    @templates = ChoreTemplate.listed.ordered.includes(:chores)
    @chart     = ChoreTemplate::ChartContents.new(current_household)
  end

  # POST /chore-templates/:id/add — copies the template's ticked chores
  # (chore_ids[]), or with none ticked every chore the chart doesn't have
  # yet, onto the household's chart (see ChoreTemplate#add_to!).
  def add
    template  = ChoreTemplate.find_by!(key: params[:id])
    selection = Array(params[:chore_ids]).compact_blank.presence
    missing   = template.missing_chores_for(current_household, only: selection)

    if missing.empty?
      return redirect_to chore_templates_path, status: :see_other,
                         notice: "Your chart already has #{selection ? "those chores" : "everything"} in \"#{template.name}\"."
    end

    category = template.add_to!(current_household, only: selection)
    redirect_to weekly_chores_path(view: "table"),
                notice: "Added #{helpers.pluralize(missing.size, "chore")} to \"#{category.name}\" on your chore chart.",
                status: :see_other
  end
end
