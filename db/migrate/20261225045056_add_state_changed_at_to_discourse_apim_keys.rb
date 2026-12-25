# frozen_string_literal: true

class AddStateChangedAtToDiscourseApimKeys < ActiveRecord::Migration[8.0]
  def change
    add_column :discourse_apim_keys, :state_changed_at, :datetime
  end
end
