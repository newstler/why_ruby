class CreateRepositoryStarSnapshots < ActiveRecord::Migration[8.2]
  def change
    create_table :repository_star_snapshots, id: { type: :string, default: -> { "uuid7()" } } do |t|
      t.references :contributed_repository, null: false, foreign_key: true, type: :string, index: false
      t.date :recorded_on, null: false
      t.integer :stars, null: false, default: 0
      t.timestamps
    end

    add_index :repository_star_snapshots, [ :contributed_repository_id, :recorded_on ], unique: true
    add_index :repository_star_snapshots, :recorded_on
  end
end
