class CreateHiddenContributions < ActiveRecord::Migration[8.1]
  def change
    create_table :hidden_contributions, id: { type: :string, default: -> { "uuid7()" } } do |t|
      t.references :user, null: false, foreign_key: true, type: :string, index: false
      t.references :contributed_repository, null: false, foreign_key: true, type: :string
      t.timestamps
    end

    add_index :hidden_contributions, [ :user_id, :contributed_repository_id ], unique: true
  end
end
