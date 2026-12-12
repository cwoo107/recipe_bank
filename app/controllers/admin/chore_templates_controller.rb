# The Chore Chart's template library (ChoreTemplate) — what households see
# at /chore-templates. Households that already added a template keep their
# own copies of its chores, so nothing here changes anyone's chart.
class Admin::ChoreTemplatesController < Admin::BaseController
  before_action :set_template, only: %i[edit update destroy reorder_chores]

  def index
    @templates = ChoreTemplate.ordered.includes(:chores)
  end

  def new
    @template = ChoreTemplate.new
    @template.chores.build
  end

  def create
    @template = ChoreTemplate.new(template_params)

    if @template.save
      redirect_to edit_admin_chore_template_path(@template), notice: "Created \"#{@template.name}\".", status: :see_other
    else
      render :new, status: :unprocessable_content
    end
  end

  def edit
  end

  def update
    if @template.update(template_params)
      redirect_to edit_admin_chore_template_path(@template), notice: "Saved \"#{@template.name}\".", status: :see_other
    else
      render :edit, status: :unprocessable_content
    end
  end

  def destroy
    @template.destroy!
    redirect_to admin_chore_templates_path, notice: "Deleted \"#{@template.name}\".", status: :see_other
  end

  # POST /admin/chore_templates/reorder — { order: [ids...] } from the list's drag-and-drop.
  def reorder
    ChoreTemplate.put_in_order!(params[:order])
    head :ok
  end

  # POST /admin/chore_templates/:id/reorder_chores — { order: [ids...] } from the form's drag-and-drop.
  def reorder_chores
    @template.chores.put_in_order!(params[:order])
    head :ok
  end

  private

  def set_template
    @template = ChoreTemplate.find_by!(key: params[:id])
  end

  # The key is set once, on create (see ChoreTemplate).
  def template_params
    permitted = [ :name, :description, { chores_attributes: [ %i[id name frequency weekday description tasks_text _destroy] ] } ]
    permitted.unshift(:key) if action_name == "create"
    params.expect(chore_template: permitted)
  end
end
