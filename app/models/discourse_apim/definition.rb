# frozen_string_literal: true

module DiscourseApim
  # The OpenAPI document Azure has for an API, for people to download
  class Definition < ActiveRecord::Base
    self.table_name = "discourse_apim_definitions"
  end
end
