# frozen_string_literal: true

module DiscourseApim
  # Somebody with an account can be given the key straight away
  class Key::Policy::HasNotJoined < Service::PolicyBase
    delegate :params, to: :context, private: true

    def call
      account.blank?
    end

    def reason
      # Most people can't look up whose an email address is
      return I18n.t("discourse_apim.errors.has_joined") if !guardian.can_see_emails?
      I18n.t("discourse_apim.errors.has_joined_as", username: account.username)
    end

    private

    def account
      @account ||= Invite.find_user_by_email(params.email)
    end
  end
end
