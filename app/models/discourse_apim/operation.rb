# frozen_string_literal: true

module DiscourseApim
  # One endpoint of an API, from the definition Azure holds. Admins can give it a better
  # example, which we keep when the rest is updated.
  class Operation < ActiveRecord::Base
    self.table_name = "discourse_apim_operations"

    belongs_to :api,
               class_name: "DiscourseApim::Api",
               foreign_key: :api_azure_id,
               primary_key: :azure_id,
               optional: true

    def label
      "#{http_method} #{path}"
    end

    # Azure lets one endpoint cover everything under an address, so we don't know what to call
    def wildcard?
      path.include?("*")
    end
  end
end
