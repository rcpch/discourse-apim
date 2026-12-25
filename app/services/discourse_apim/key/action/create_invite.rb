# frozen_string_literal: true

module DiscourseApim
  # An invitation to join. Discourse emails it when its process_bulk_invite_emails job next runs.
  class Key::Action::CreateInvite < Service::ActionBase
    option :email
    option :message
    option :guardian

    def call
      emailed_status = Invite.emailed_status_types[:bulk_pending]
      invite = Invite.generate(guardian.user, email:, emailed_status:)
      # Discourse reuses one that hasn't run out, with its old message. If they'd only made that
      # one for its link, it wouldn't be emailed either.
      invite.update(custom_message: message, emailed_status:)
      invite
    rescue ActiveRecord::RecordInvalid => error
      # Such as when the site doesn't allow their address. Its errors say why.
      error.record
    end
  end
end
