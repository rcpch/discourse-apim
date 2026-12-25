# frozen_string_literal: true

module DiscourseApim
  class MailboxSerializer < ApplicationSerializer
    attributes :id, :email, :frequency, :confirmed

    def frequency
      object.current_choice
    end

    def confirmed
      object.confirmed_at.present?
    end
  end
end
