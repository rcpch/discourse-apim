# frozen_string_literal: true

module DiscourseApim
  # The OpenAPI document Azure has for an API, for people to download
  class Definition < ActiveRecord::Base
    self.table_name = "discourse_apim_definitions"
  end
end

# == Schema Information
#
# Table name: discourse_apim_definitions
#
#  id             :bigint           not null, primary key
#  document       :text             not null
#  parser_version :integer          not null
#  created_at     :datetime         not null
#  updated_at     :datetime         not null
#  api_azure_id   :string           not null
#
# Indexes
#
#  index_discourse_apim_definitions_on_api_azure_id  (api_azure_id) UNIQUE
#
