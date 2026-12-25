# frozen_string_literal: true

module DiscourseApim
  class UsageReportLineSerializer < ApplicationSerializer
    attributes(*(UsageReport::Line.members - [:keys]))

    has_many :keys, serializer: CustomerKeySerializer, embed: :objects
  end
end
