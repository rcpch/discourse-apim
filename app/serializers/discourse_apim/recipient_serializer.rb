# frozen_string_literal: true

module DiscourseApim
  # How often somebody gets a report, and what else they could choose
  class RecipientSerializer < ApplicationSerializer
    attributes :choices, :frequency, :email

    def frequency
      object.current_choice
    end

    def email
      object.address
    end
  end
end
