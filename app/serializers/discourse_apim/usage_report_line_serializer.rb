# frozen_string_literal: true

module DiscourseApim
  class UsageReportLineSerializer < ApplicationSerializer
    attributes(*UsageReport::Line.members)
  end
end
