# frozen_string_literal: true

class AddDiscourseApimReference < ActiveRecord::Migration[8.0]
  def change
    create_table :discourse_apim_operations do |t|
      t.string :api_azure_id, null: false
      t.string :azure_id, null: false
      t.integer :position, null: false
      t.string :http_method, null: false
      t.string :path, null: false
      t.string :name, null: false
      t.text :description
      t.string :tag
      t.boolean :deprecated, null: false, default: false
      t.jsonb :parameters, null: false, default: []
      t.jsonb :request_body
      t.jsonb :responses, null: false, default: []
      t.jsonb :custom_example
      t.boolean :try_it, null: false, default: false
      t.timestamps
    end
    add_index :discourse_apim_operations, %i[api_azure_id azure_id], unique: true

    create_table :discourse_apim_definitions do |t|
      t.string :api_azure_id, null: false, index: { unique: true }
      t.text :document, null: false
      t.integer :parser_version, null: false
      t.timestamps
    end

    add_column :discourse_apim_apis, :listed, :boolean
    add_column :discourse_apim_apis, :first_operation_azure_id, :string
  end
end
