# frozen_string_literal: true

class AddTopicToDiscourseApimNotes < ActiveRecord::Migration[8.0]
  def change
    add_column :discourse_apim_notes, :topic_id, :bigint
  end
end
