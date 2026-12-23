# frozen_string_literal: true

module DiscourseApim
  class Api < ActiveRecord::Base
    self.table_name = "discourse_apim_apis"

    has_many :operations,
             -> { order(:position) },
             class_name: "DiscourseApim::Operation",
             foreign_key: :api_azure_id,
             primary_key: :azure_id
  end
end
