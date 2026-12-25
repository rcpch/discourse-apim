# frozen_string_literal: true

class KeepDiscourseApimEnabledWhereItIsUsed < ActiveRecord::Migration[8.0]
  # The plugin used to be on by default, so sites never had to save this
  def up
    execute <<~SQL
      INSERT INTO site_settings (name, data_type, value, created_at, updated_at)
      SELECT 'discourse_apim_enabled', 5, 't', NOW(), NOW()
      FROM site_settings
      WHERE name = 'discourse_apim_azure_service_name' AND value <> ''
      ON CONFLICT DO NOTHING
    SQL
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
