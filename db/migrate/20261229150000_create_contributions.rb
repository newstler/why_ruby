class CreateContributions < ActiveRecord::Migration[8.1]
  def change
    create_table :contributed_repositories, id: { type: :string, default: -> { "uuid7()" } } do |t|
      t.string :github_id, null: false
      t.string :name_with_owner, null: false
      t.text :description
      t.string :language
      t.integer :stars, null: false, default: 0
      t.integer :merged_prs_count, null: false, default: 0
      t.boolean :fork, null: false, default: false
      t.boolean :available, null: false, default: true
      t.datetime :refreshed_at
      t.timestamps
    end
    add_index :contributed_repositories, :github_id, unique: true

    create_table :merged_pull_requests, id: { type: :string, default: -> { "uuid7()" } } do |t|
      t.references :user, null: false, foreign_key: true, type: :string, index: false
      t.references :contributed_repository, null: false, foreign_key: true, type: :string
      t.integer :number, null: false
      t.datetime :merged_at, null: false
      t.timestamps
    end
    add_index :merged_pull_requests, [ :user_id, :contributed_repository_id, :number ],
      unique: true, name: "index_merged_pull_requests_uniqueness"

    create_table :contribution_snapshots, id: { type: :string, default: -> { "uuid7()" } } do |t|
      t.references :user, null: false, foreign_key: true, type: :string, index: false
      t.date :recorded_on, null: false
      t.integer :stars, null: false, default: 0
      t.integer :score, null: false, default: 0
      t.integer :score_today, null: false, default: 0
      t.integer :merged_prs_count, null: false, default: 0
      t.integer :repos_count, null: false, default: 0
      t.timestamps
    end
    add_index :contribution_snapshots, [ :user_id, :recorded_on ], unique: true

    add_column :users, :contribution_score, :integer, null: false, default: 0
    add_column :users, :contribution_score_today, :integer, null: false, default: 0
    add_column :users, :contributed_repos_count, :integer, null: false, default: 0
    add_column :users, :contributed_prs_count, :integer, null: false, default: 0
    add_column :users, :contributions_synced_at, :datetime
  end
end
