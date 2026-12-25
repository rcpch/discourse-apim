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
      render_reports
    end

    def example
      recipient = Recipient.for_user(current_user, @owner)
      recipient.save! if recipient.new_record?
      report = Report.new(@owner, recipient.report_frequency || "monthly")
      Email::Sender.new(Mailer.report(recipient, report), :apim_report, current_user).send

      head :no_content
    end

    def add_mailbox
      Recipient::AddMailbox.call(service_params.deep_merge(owner: @owner)) do
        on_success do |mailbox:|
          status = mailbox.previously_new_record? ? :created : :ok
          render_reports(status:)
        end
        on_failed_contract { |contract| render_problem(contract) }
        on_failed_policy(:can_manage_group) { raise Discourse::InvalidAccess }
        on_failed_policy(:has_room) { render_problem(too_many_mailboxes) }
        on_model_errors(:mailbox) { |mailbox| render_problem(mailbox) }
        on_failure { render json: failed_json, status: :unprocessable_entity }
      end
    end

    def remove_mailbox
      raise Discourse::InvalidAccess if !guardian.can_manage_apim_owner?(@owner)
      Recipient.for_owner(@owner).mailboxes.find(params[:id]).destroy!
      render_reports
    end

    private

    def render_reports(status: :ok)
      reports = OwnerPage.new(@owner, guardian).reports
      render_serialized(reports, OwnerRecipientSerializer, root: false, status:)
    end

    def too_many_mailboxes
      I18n.t("discourse_apim.errors.too_many_mailboxes", count: Recipient::MAX_MAILBOXES)
    end

    # Admins can look at anyone's page, but not choose which emails they get
    def find_own_owner
      @owner = find_owner
      raise Discourse::InvalidAccess if @owner.is_a?(User) && @owner != current_user
    end
  end
end
