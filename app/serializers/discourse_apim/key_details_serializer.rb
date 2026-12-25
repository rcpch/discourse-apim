# frozen_string_literal: true

module DiscourseApim
  class KeyDetailsSerializer < ApplicationSerializer
    attributes :days,
               :endpoints,
               :problems,
               :problems_known_from,
               :can_message,
               :write_to,
               :invitation

    has_many :notes, serializer: NoteSerializer, embed: :objects
    has_many :years, serializer: YearlyUsageSerializer, embed: :objects

    delegate :key, to: :object, private: true

    def include_notes?
      scope.can_see_apim_dashboard?
    end
    alias include_can_message? include_notes?
    alias include_write_to? include_notes?

    def can_message
      key.owner.present? && scope.can_send_private_message?(key.owner)
    end

    # For your team to start from, in the language the rest of the email will be in
    def invitation
      locale = SiteSetting.default_locale

      {
        email: key.invited_email || object.write_to,
        message: I18n.t("discourse_apim.invitation", locale:, name: key.name),
      }
    end

    def include_invitation?
      scope.can_invite_apim_owner?
    end
  end
end
