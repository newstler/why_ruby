class AddEmailSetByUserAtToUsers < ActiveRecord::Migration[8.2]
  def change
    add_column :users, :email_set_by_user_at, :datetime
  end
end
