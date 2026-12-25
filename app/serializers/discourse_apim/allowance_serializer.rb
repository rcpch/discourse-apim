# frozen_string_literal: true

module DiscourseApim
  class AllowanceSerializer < ApplicationSerializer
    attributes :limit,
               :used,
               :remaining,
               :percent,
               :enforced,
               :starts_at,
               :counts_from,
               :ends_at,
               :resets_often,
               :runs_out_at

    def percent
      (object.share * 100).floor
    end

    def resets_often
      object.resets_often?
    end
  end
end
