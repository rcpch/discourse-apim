# frozen_string_literal: true

module DiscourseApim
  class YearlyUsageSerializer < ApplicationSerializer
    attributes :name, :starts_on, :calls, :months
  end
end
