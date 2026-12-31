# Marks the team made for somebody without a company, so that renaming it or them
# doesn't make another one. Existing teams are marked on their owner's next sync.
class AddPersonalOwnerToTeams < ActiveRecord::Migration[8.2]
  def change
    add_reference :teams, :personal_owner, type: :string,
      foreign_key: { to_table: :users }, index: { unique: true }
  end
end
