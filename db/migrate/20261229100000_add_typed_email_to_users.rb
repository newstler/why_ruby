class AddTypedEmailToUsers < ActiveRecord::Migration[8.2]
  def change
    add_column :users, :email_set_by_user_at, :datetime
    add_column :users, :unconfirmed_email, :string
  end
end
