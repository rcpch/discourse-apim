# frozen_string_literal: true

class AddPlanChangedAtToDiscourseApimKeys < ActiveRecord::Migration[8.0]
  def change
    add_column :discourse_apim_keys, :plan_changed_at, :datetime
  end
end
