# frozen_string_literal: true

class AddDiscourseApimKeyFingerprints < ActiveRecord::Migration[8.0]
  def change
    add_column :discourse_apim_keys, :fingerprints, :string, array: true, null: false, default: []
    add_column :discourse_apim_keys, :fingerprinted_at, :datetime
    add_index :discourse_apim_keys, :fingerprints, using: :gin
  end
end
