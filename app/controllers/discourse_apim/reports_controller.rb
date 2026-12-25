# frozen_string_literal: true

module DiscourseApim
  class ReportsController < BaseController
    before_action :find_own_owner
    before_action(only: :example) { limit("example-report", 5, 1.hour) }
    before_action(only: :add_mailbox) { limit("add-mailbox", 10, 1.day) }

    def update
      recipient = Recipient.for_user(current_user, @owner)
      recipient.frequency = params[:frequency] if params.key?(:frequency)

      if params.key?(:go_live)
        watching = ActiveModel::Type::Boolean.new.cast(params[:go_live])
        recipient.go_live_until = watching ? TimeWindows.today + Recipient::GO_LIVE_DAYS : nil
      end

      recipient.save!
      render json: OwnerPage.new(@owner, guardian).reports
    end

    def example
      recipient = Recipient.for_user(current_user, @owner)
      recipient.save! if recipient.new_record?
      report = Report.new(@owner, recipient.report_frequency || "monthly")
      Email::Sender.new(Mailer.report(recipient, report), :apim_report, current_user).send

      head :no_content
    end

    def add_mailbox
      if !@owner.is_a?(Group) || !guardian.can_manage_apim_owner?(@owner)
        raise Discourse::InvalidAccess
      end

      mailboxes = Recipient.for_owner(@owner).mailboxes
      email = params.require(:email).to_s.strip.downcase
      recipient = mailboxes.find_by(email: email)

      if !recipient
        if mailboxes.count >= Recipient::MAX_MAILBOXES
          return(
            render_json_error(
              I18n.t("discourse_apim.errors.too_many_mailboxes", count: Recipient::MAX_MAILBOXES),
            )
          )
        end

        recipient =
          mailboxes.new(
            email: email,
            owner_group_id: @owner.id,
            frequency: SiteSetting.discourse_apim_default_report_frequency,
            invited_by_id: current_user.id,
          )
        return render_json_error(recipient) if !recipient.save
      end

      if !recipient.confirmed_at
        ::Jobs.enqueue(::Jobs::DiscourseApim::SendMailboxConfirmation, recipient_id: recipient.id)
      end
      status = recipient.previously_new_record? ? :created : :ok
      render json: OwnerPage.new(@owner, guardian).reports, status:
    end

    def remove_mailbox
      raise Discourse::InvalidAccess if !guardian.can_manage_apim_owner?(@owner)
      Recipient.for_owner(@owner).mailboxes.find(params[:id]).destroy!
      render json: OwnerPage.new(@owner, guardian).reports
    end

    private

    # Admins can look at anyone's page, but not choose which emails they get
    def find_own_owner
      @owner = find_owner
      raise Discourse::InvalidAccess if @owner.is_a?(User) && @owner != current_user
    end
  end
end
