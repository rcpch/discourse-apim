# frozen_string_literal: true

class CreateDiscourseApimTables < ActiveRecord::Migration[8.0]
  def change
    create_table :discourse_apim_plans do |t|
      t.string :azure_id, null: false, index: { unique: true }
      t.string :name, null: false
      t.text :description
      t.boolean :self_service, null: false, default: false
      t.boolean :published, null: false, default: false
      t.boolean :hidden, null: false, default: false
      t.bigint :quota_calls
      t.bigint :quota_seconds
      t.bigint :rate_calls
      t.bigint :rate_seconds
      t.integer :guide_calls_per_month
      t.string :api_ids, array: true, null: false, default: []
      t.timestamps
    end

    create_table :discourse_apim_apis do |t|
      t.string :azure_id, null: false, index: { unique: true }
      t.string :name, null: false
      t.text :description
      t.string :base_url
      t.string :key_header
      t.string :version_header
      t.string :version_query
      t.timestamps
    end

    create_table :discourse_apim_keys do |t|
      t.string :azure_id, null: false, index: { unique: true }
      t.string :display_name
      t.string :state, null: false
      t.string :plan_azure_id, index: true
      t.string :api_azure_id
      t.string :azure_user_id, index: true
      t.string :azure_user_name
      t.string :azure_user_email
      t.integer :user_id, index: true
      t.integer :group_id, index: true
      t.boolean :assigned, null: false, default: false
      t.integer :guide_calls_per_month
      t.string :active_slot, null: false, default: "primary"
      t.datetime :replacing_since
      t.datetime :azure_created_at
      t.datetime :last_called_at
      t.timestamps
    end

    create_table :discourse_apim_usages do |t|
      t.bigint :key_id, null: false
      t.boolean :hourly, null: false
      t.datetime :starts_at, null: false
      t.integer :success, null: false, default: 0
      t.integer :blocked, null: false, default: 0
      t.integer :failed, null: false, default: 0
      t.integer :other, null: false, default: 0
      t.float :average_ms
    end
    add_index :discourse_apim_usages,
              %i[key_id hourly starts_at],
              unique: true,
              name: "idx_discourse_apim_usages_unique"
    add_index :discourse_apim_usages, %i[hourly starts_at]

    create_table :discourse_apim_alerts do |t|
      t.bigint :key_id, null: false
      t.string :kind, null: false
      t.string :period, null: false
      t.jsonb :details, null: false, default: {}
      t.datetime :resolved_at
      t.timestamps
    end
    add_index :discourse_apim_alerts, %i[key_id kind period], unique: true

    create_table :discourse_apim_recipients do |t|
      t.integer :user_id
      t.string :email
      t.integer :owner_user_id
      t.integer :owner_group_id
      t.string :frequency, null: false
      t.date :go_live_until
      t.string :last_period
      t.datetime :idle_notice_at
      t.string :token, null: false, index: { unique: true }
      t.datetime :confirmed_at
      t.integer :invited_by_id
      t.timestamps
    end
    add_index :discourse_apim_recipients,
              %i[owner_user_id user_id],
              unique: true,
              where: "owner_user_id IS NOT NULL",
              name: "idx_discourse_apim_recipients_personal"
    add_index :discourse_apim_recipients,
              %i[owner_group_id user_id],
              unique: true,
              where: "owner_group_id IS NOT NULL AND user_id IS NOT NULL",
              name: "idx_discourse_apim_recipients_member"
    add_index :discourse_apim_recipients,
              %i[owner_group_id email],
              unique: true,
              where: "owner_group_id IS NOT NULL AND email IS NOT NULL",
              name: "idx_discourse_apim_recipients_mailbox"
  end
end
