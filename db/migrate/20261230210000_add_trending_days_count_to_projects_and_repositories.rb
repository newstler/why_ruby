class AddTrendingDaysCountToProjectsAndRepositories < ActiveRecord::Migration[8.0]
  def change
    add_column :projects, :trending_days_count, :integer, default: 0, null: false
    add_column :contributed_repositories, :trending_days_count, :integer, default: 0, null: false
  end
end
