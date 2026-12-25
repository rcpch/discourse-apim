# frozen_string_literal: true

class CreateDiscourseApimApiUsages < ActiveRecord::Migration[8.0]
  def change
    create_table :discourse_apim_api_usages do |t|
      t.string :api_azure_id, null: false
      t.date :date, null: false
      t.integer :calls, null: false
      t.float :average_ms
      # Azure's reports don't have any of these
      t.integer :failed
      t.integer :slow
      t.integer :keys_used
      t.integer :keys_failed
    end
    add_index :discourse_apim_api_usages, %i[api_azure_id date], unique: true
  end
end
