class StepsController < ApplicationController
  include ActionView::RecordIdentifier
  # Limited members can look but not change these (see ApplicationController).
  before_action :require_household_admin!
  before_action :set_recipe
  before_action :set_step, only: %i[ edit update destroy ]

  def new
    @step = @recipe.steps.build
  end

  def edit
  end

  def create
    @step = @recipe.steps.build(step_params)

    if @step.save
      respond_to do |format|
        # Inline on the recipe page (a frame) the list updates in place. From
        # the app's native modal (a whole-page submit) there's nothing to
        # stream into: close it and reload the recipe underneath.
        format.turbo_stream do
          render turbo_stream: turbo_stream.replace("recipe_steps", partial: "recipes/recipe_steps", locals: { recipe: @recipe })
        end unless native_modal_submit?
        format.html { native_refresh_or_redirect_to @recipe, notice: "Step added successfully." }
      end
    else
      render :new, status: :unprocessable_entity
    end
  end

  def update
    if @step.update(step_params)
      respond_to do |format|
        format.turbo_stream do
          render turbo_stream: turbo_stream.replace(dom_id(@step), partial: "steps/step", locals: { recipe: @recipe, step: @step })
        end unless native_modal_submit?
        format.html { native_refresh_or_redirect_to @recipe, notice: "Step updated successfully." }
      end
    else
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    @step.destroy

    respond_to do |format|
      format.turbo_stream do
        render turbo_stream: turbo_stream.replace("recipe_steps", partial: "recipes/recipe_steps", locals: { recipe: @recipe })
      end
      format.html { redirect_to @recipe, notice: "Step deleted." }
    end
  end

  def reorder
    params[:order].each_with_index do |id, index|
      @recipe.steps.find(id).update(position: index + 1)
    end

    head :ok
  end

  private

  # The step form submitted from its own page in the app (a native modal),
  # rather than inline in a frame on the recipe page.
  def native_modal_submit?
    native_app? && !turbo_frame_request?
  end

  def set_recipe
    @recipe = Recipe.find(params[:recipe_id])
  end

  def set_step
    @step = @recipe.steps.find(params[:id])
  end

  def step_params
    params.require(:step).permit(:content)
  end
end