# frozen_string_literal: true

class CreateDiscourseApimIdleChecks < ActiveRecord::Migration[8.0]
  def change
    create_table :discourse_apim_idle_checks do |t|
      t.bigint :key_id, null: false, index: true
      t.integer :user_id, null: false
      t.string :token, null: false, index: true
      # Only if they were asked by email
      t.string :email
      t.date :due_on, null: false
      t.string :outcome
      t.datetime :resolved_at
      t.bigint :notice_id
      t.timestamps
    end

    # So that nobody can be asked about the same key twice at once
    add_index :discourse_apim_idle_checks,
              :key_id,
              unique: true,
              where: "outcome IS NULL",
              name: "idx_discourse_apim_idle_checks_open"
  end
end
