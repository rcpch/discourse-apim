# frozen_string_literal: true

class AddRequestableToDiscourseApimPlans < ActiveRecord::Migration[8.0]
  def change
    add_column :discourse_apim_plans, :requestable, :boolean, null: false, default: false
  end
end
