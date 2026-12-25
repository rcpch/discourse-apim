# frozen_string_literal: true

module DiscourseApim
  # Calls by one key to one endpoint in one UTC day, whether or not they worked
  class EndpointUsage < ActiveRecord::Base
    self.table_name = "discourse_apim_endpoint_usages"

    # As far back as the pages go
    RETENTION = CallError::RETENTION

    belongs_to :key, class_name: "DiscourseApim::Key"
  end
end

# == Schema Information
#
# Table name: discourse_apim_endpoint_usages
#
#  id                 :bigint           not null, primary key
#  calls              :integer          not null
#  starts_at          :datetime         not null
#  api_azure_id       :string           default(""), not null
#  key_id             :bigint           not null
#  operation_azure_id :string           default(""), not null
#
# Indexes
#
#  idx_discourse_apim_endpoint_usages_unique          (key_id,starts_at,api_azure_id,operation_azure_id) UNIQUE
#  index_discourse_apim_endpoint_usages_on_starts_at  (starts_at)
#
