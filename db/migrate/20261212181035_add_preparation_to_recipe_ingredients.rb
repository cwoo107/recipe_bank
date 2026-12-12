class AddPreparationToRecipeIngredients < ActiveRecord::Migration[8.1]
  def change
    add_column :recipe_ingredients, :preparation, :string
  end
end
