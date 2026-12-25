# frozen_string_literal: true

class CreateDiscourseApimOwnerNotices < ActiveRecord::Migration[8.0]
  def change
    create_table :discourse_apim_owner_notices do |t|
      t.bigint :key_id, null: false, index: true
      t.integer :user_id, null: false
      t.string :kind, null: false
      t.text :reason, null: false
      t.date :due_on
      t.datetime :resolved_at
      t.timestamps
    end
  end
end
