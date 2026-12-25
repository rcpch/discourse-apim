# frozen_string_literal: true

require_relative "../../support/fake_azure"

RSpec.describe DiscourseApim::Key::InviteOwner do
  describe described_class::Contract, type: :model do
    it { is_expected.to validate_presence_of(:key_id) }
    it { is_expected.to allow_value("jo@clinic.example").for(:email) }
    it { is_expected.not_to allow_value("nonsense").for(:email) }
    it { is_expected.to validate_length_of(:message).is_at_most(1000) }
  end

  describe ".call" do
    subject(:result) { described_class.call(params:, **dependencies) }

    fab!(:acting_user, :user)
    fab!(:team) { Fabricate(:group, users: [acting_user]) }

    let(:azure) { FakeAzure.new }
    let(:clinic_key) { key("free-clinic") }
    let(:params) { { key_id:, email:, message: "This is for your key" } }
    let(:key_id) { clinic_key.id }
    let(:email) { "Jo@Clinic.example" }
    let(:dependencies) { { guardian: acting_user.guardian } }

    before do
      set_up_apim
      SiteSetting.discourse_apim_dashboard_groups = team.id.to_s
      SiteSetting.discourse_apim_manager_groups = team.id.to_s
      SiteSetting.invite_allowed_groups = team.id.to_s
      azure.add_account("clinic", email: "it@clinic.example")
      sync
    end

    def already_invited(email, by: acting_user)
      clinic_key.update!(invited_email: email, invited_by: by)
      Fabricate(:invite, email:, invited_by: by, custom_message: "An earlier message")
    end

    context "when the contract isn't valid" do
      let(:email) { "nonsense" }

      it { is_expected.to fail_a_contract }
    end

    context "when they can only look at the dashboard" do
      before { SiteSetting.discourse_apim_manager_groups = Group::AUTO_GROUPS[:admins].to_s }

      it { is_expected.to fail_a_policy(:can_invite_owner) }
    end

    context "when they can't send invitations" do
      before { SiteSetting.invite_allowed_groups = Group::AUTO_GROUPS[:admins].to_s }

      it { is_expected.to fail_a_policy(:can_invite_owner) }
    end

    context "when the site doesn't send invitations by email" do
      before { SiteSetting.allow_email_invites = false }

      it { is_expected.to fail_a_policy(:can_invite_owner) }
    end

    context "when the key doesn't exist" do
      let(:key_id) { 0 }

      it { is_expected.to fail_to_find_a_model(:key) }
    end

    context "when a customer already owns the key" do
      before { clinic_key.update!(user: Fabricate(:user)) }

      it { is_expected.to fail_a_policy(:customer_cannot_see_key) }
    end

    context "when a group owns the key, even with only the team in it" do
      before { clinic_key.update!(group: team) }

      it { is_expected.to fail_a_policy(:customer_cannot_see_key) }
    end

    context "when the person already has an account" do
      before { Fabricate(:user, email: "jo@clinic.example") }

      it "fails, without saying whose it is" do
        expect(result).to fail_a_policy(:has_not_joined)
        expect(result["result.policy.has_not_joined"].reason).to eq(
          I18n.t("discourse_apim.errors.has_joined"),
        )
      end
    end

    context "when an admin invites someone who already has an account" do
      fab!(:acting_user, :admin)
      fab!(:jo) { Fabricate(:user, email: "jo@clinic.example") }

      it "fails, and says whose it is" do
        expect(result).to fail_a_policy(:has_not_joined)
        expect(result["result.policy.has_not_joined"].reason).to eq(
          I18n.t("discourse_apim.errors.has_joined_as", username: jo.username),
        )
      end
    end

    context "when they've sent too many invitations" do
      before do
        RateLimiter.enable
        SiteSetting.max_invites_per_day = 1
        already_invited("kim@clinic.example")
      end

      it { is_expected.to fail_to_find_a_model(:invite) }

      it "leaves the last person's invitation as it was" do
        result

        expect(Invite.sole.email).to eq("kim@clinic.example")
        expect(clinic_key.reload.invited_email).to eq("kim@clinic.example")
      end
    end

    context "when nobody owns the key" do
      it { is_expected.to run_successfully }

      it "emails them an invitation" do
        expect { result }.to change { Jobs::ProcessBulkInviteEmails.jobs.size }.by(1)
        expect(Invite.sole).to have_attributes(
          email: "jo@clinic.example",
          custom_message: "This is for your key",
          invited_by: acting_user,
        )
      end

      it "remembers who was invited, by whom and when" do
        freeze_time
        result

        expect(clinic_key.reload).to have_attributes(
          invited_email: "jo@clinic.example",
          invited_by: acting_user,
          invited_at: eq_time(Time.now),
        )
      end

      # Moderators can read the log, but might not be allowed to see email addresses
      it "logs it, without their email address" do
        result

        log = UserHistory.where(custom_type: "apim_owner_invited").sole
        expect(log).to have_attributes(acting_user:, details: include("free-clinic"))
        expect(log.details).not_to include("jo@clinic.example")
      end
    end

    context "when someone on the team is looking after the key" do
      before { clinic_key.update!(user: acting_user) }

      it "leaves it with them until the person joins" do
        expect(result).to run_successfully
        expect(clinic_key.reload).to have_attributes(
          user: acting_user,
          invited_email: "jo@clinic.example",
        )
      end
    end

    context "when the person only has a staged account" do
      before { Fabricate(:staged, email: "jo@clinic.example") }

      it { is_expected.to run_successfully }
    end

    context "when a different person has already been invited" do
      before { already_invited("kim@clinic.example") }

      it "withdraws their invitation" do
        result

        expect(Invite.pluck(:email)).to eq(["jo@clinic.example"])
      end
    end

    context "when the same person has already been invited" do
      before { already_invited("jo@clinic.example") }

      it "changes the message, without leaving two invitations" do
        result

        expect(Invite.pluck(:custom_message)).to eq(["This is for your key"])
      end
    end

    context "when they'd made the same person a link, without emailing it" do
      before { Invite.generate(acting_user, email: "jo@clinic.example", skip_email: true) }

      it "emails it to them" do
        expect { result }.to change { Jobs::ProcessBulkInviteEmails.jobs.size }.by(1)
        expect(Invite.sole.emailed_status).to eq(Invite.emailed_status_types[:bulk_pending])
      end
    end

    context "when someone else on the team has already invited them" do
      before { already_invited("jo@clinic.example", by: Fabricate(:admin)) }

      it "changes the message, without leaving two invitations" do
        result

        expect(Invite.pluck(:custom_message)).to eq(["This is for your key"])
      end
    end
  end
end
