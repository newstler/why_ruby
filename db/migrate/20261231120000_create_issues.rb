class CreateIssues < ActiveRecord::Migration[8.2]
  def change
    create_table :issues, id: { type: :string, default: -> { "uuid7()" } } do |t|
      t.references :post, null: false, type: :string, foreign_key: true, index: { unique: true }
      t.date :period_start, null: false
      t.date :period_end, null: false
      t.json :figures, null: false, default: {}
      t.json :sections, null: false, default: {}
      t.json :excluded, null: false, default: []
      t.string :resend_broadcast_id
      t.datetime :sending_started_at
      t.datetime :sent_at
      t.text :send_error
      t.datetime :contacts_synced_at
      t.timestamps
    end

    add_column :settings, :resend_api_key, :string
    add_column :settings, :resend_webhook_secret, :string
    add_column :settings, :resend_segment_id, :string
    add_column :settings, :resend_from, :string
  end
end
