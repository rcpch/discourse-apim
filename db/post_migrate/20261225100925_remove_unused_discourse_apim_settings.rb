# frozen_string_literal: true

class RemoveUnusedDiscourseApimSettings < ActiveRecord::Migration[8.0]
  def up
    execute <<~SQL
      DELETE FROM site_settings
      WHERE name IN (
        'discourse_apim_azure_additional_reporting_management_key',
        'discourse_apim_azure_additional_reporting_service_name',
        'discourse_apim_azure_management_key',
        'discourse_apim_reporting_enabled'
      )
    SQL
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
