# frozen_string_literal: true

class AddDiscourseApimCallErrors < ActiveRecord::Migration[8.0]
  def change
    create_table :discourse_apim_call_errors do |t|
      t.bigint :key_id, null: false
      t.datetime :starts_at, null: false
      t.string :api_azure_id, null: false, default: ""
      t.string :operation_azure_id, null: false, default: ""
      t.integer :code, null: false
      t.string :reason, null: false, default: ""
      t.integer :calls, null: false
      t.datetime :last_at, null: false
    end
    add_index :discourse_apim_call_errors,
              %i[key_id starts_at api_azure_id operation_azure_id code reason],
              unique: true,
              name: "idx_discourse_apim_call_errors_unique"
    add_index :discourse_apim_call_errors, :starts_at
  end
end
