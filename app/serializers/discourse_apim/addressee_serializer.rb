# frozen_string_literal: true

module DiscourseApim
  class AddresseeSerializer < ApplicationSerializer
    attributes :name, :customer, :key_ids, :plans

    def key_ids
      object.keys.map(&:id)
    end

    def plans
      object.keys.map(&:name).uniq
    end
  end
end
