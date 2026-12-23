# frozen_string_literal: true

class AddDiscourseApimInsights < ActiveRecord::Migration[8.0]
  def change
    add_column :discourse_apim_keys, :organisation, :string
    add_column :discourse_apim_keys, :purpose, :text
    add_column :discourse_apim_keys, :contact, :string
    add_column :discourse_apim_keys, :arrangement, :string
    add_column :discourse_apim_keys, :follow_up_after, :date
    add_column :discourse_apim_plans, :arrangement, :string

    add_column :discourse_apim_recipients, :team, :boolean, null: false, default: false
    add_index :discourse_apim_recipients,
              :user_id,
              unique: true,
              where: "team",
              name: "idx_discourse_apim_recipients_team"

    create_table :discourse_apim_endpoint_usages do |t|
      t.bigint :key_id, null: false
      t.datetime :starts_at, null: false
      t.string :api_azure_id, null: false, default: ""
      t.string :operation_azure_id, null: false, default: ""
      t.integer :calls, null: false
    end
    add_index :discourse_apim_endpoint_usages,
              %i[key_id starts_at api_azure_id operation_azure_id],
              unique: true,
              name: "idx_discourse_apim_endpoint_usages_unique"
    add_index :discourse_apim_endpoint_usages, :starts_at

    create_table :discourse_apim_matches do |t|
      t.bigint :key_id, null: false
      t.bigint :other_key_id, null: false
      t.float :share, null: false
      t.timestamps
    end
    add_index :discourse_apim_matches, %i[key_id other_key_id], unique: true

    create_table :discourse_apim_notes do |t|
      t.bigint :key_id, null: false, index: true
      t.integer :user_id
      t.text :text, null: false, default: ""
      t.date :hide_until
      t.timestamps
    end
  end
end
