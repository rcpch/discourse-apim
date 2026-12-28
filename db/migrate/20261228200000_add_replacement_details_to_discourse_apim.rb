# frozen_string_literal: true

class AddReplacementDetailsToDiscourseApim < ActiveRecord::Migration[8.0]
  def change
    add_column :discourse_apim_keys, :replaced_at, :datetime
    add_column :discourse_apim_owner_notices, :new_spare, :boolean, null: false, default: false
  end
end
