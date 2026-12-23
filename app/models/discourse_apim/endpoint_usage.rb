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
