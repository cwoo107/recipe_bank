# A spreadsheet of chores on its way onto the Chore Chart (ChoreImport): the
# uploaded file waits here between the mapping and preview steps, and is
# cleared once imported (or by PurgeStaleUploadsJob if it never is).
class CreateChoreImports < ActiveRecord::Migration[8.1]
  def change
    create_table :chore_imports do |t|
      t.references :household, null: false, foreign_key: true
      t.references :user, null: false, foreign_key: true
      t.binary :source_file
      t.string :source_filename
      t.string :source_format, null: false
      t.json :mapping
      t.datetime :imported_at

      t.timestamps
    end
  end
end
