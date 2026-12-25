# frozen_string_literal: true

module DiscourseApim
  # Discourse checks each message as it's sent. That happens in the background, where nobody
  # would find out, so this checks one of them first.
  class Key::Policy::MessageIsAcceptable < Service::PolicyBase
    delegate :addressees, :params, to: :context, private: true

    def call
      !includes_key? && draft.valid?
    end

    def reason
      return I18n.t("discourse_apim.errors.key_in_message") if includes_key?
      draft.errors.full_messages.to_sentence
    end

    private

    # It'd be taken out of what customers get, but by then it would be in the staff action log
    def includes_key?
      KeyGuard.on? && KeyGuard.find("#{params.title}\n#{params.message}").any?
    end

    def draft
      @draft ||=
        addressees.first.compose(title: params.title, message: params.message, from: guardian.user)
    end
  end
end
