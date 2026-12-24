# frozen_string_literal: true

class AddInvitedOwnerToDiscourseApimKeys < ActiveRecord::Migration[8.0]
  def change
    add_column :discourse_apim_keys, :invited_email, :string
    add_column :discourse_apim_keys, :invited_by_id, :integer
    add_column :discourse_apim_keys, :invited_at, :datetime
  end
end
