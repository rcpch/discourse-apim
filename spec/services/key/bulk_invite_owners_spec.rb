# frozen_string_literal: true

require_relative "../../support/fake_azure"

RSpec.describe DiscourseApim::Key::BulkInviteOwners do
  describe described_class::Contract, type: :model do
    it { is_expected.to validate_presence_of(:key_ids) }
    it { is_expected.to validate_length_of(:message).is_at_most(1000) }
  end

  describe ".call" do
    subject(:result) { described_class.call(params:, **dependencies) }

    fab!(:acting_user, :admin)

    let(:azure) { FakeAzure.new }
    let(:clinic_key) { key("free-clinic") }
    let(:ward_key) { key("free-ward") }
    let(:council_key) { key("free-council") }
    let(:params) { { key_ids:, message: "This is for your key" } }
    let(:key_ids) { [clinic_key.id, ward_key.id, council_key.id] }
    let(:dependencies) { { guardian: acting_user.guardian } }

    before do
      set_up_apim
      %w[clinic ward council].each { |name| azure.add_account(name, email: "it@#{name}.example") }
      sync
    end

    context "when the contract isn't valid" do
      let(:key_ids) { [] }

      it { is_expected.to fail_a_contract }
    end

    context "when they aren't an admin, but can invite customers one at a time" do
      fab!(:acting_user, :user)
      fab!(:team) { Fabricate(:group, users: [acting_user]) }

      before do
        SiteSetting.discourse_apim_dashboard_groups = team.id.to_s
        SiteSetting.discourse_apim_manager_groups = team.id.to_s
        SiteSetting.invite_allowed_groups = team.id.to_s
      end

      it "doesn't let them invite lots at once" do
        expect(acting_user.guardian.can_invite_apim_owner?).to eq(true)
        expect(result).to fail_a_policy(:can_invite_owners)
      end
    end

    context "when the site doesn't let anyone invite lots of people at once" do
      before { SiteSetting.allow_bulk_invite = false }

      it { is_expected.to fail_a_policy(:can_invite_owners) }
    end

    context "when the site doesn't send invitations by email" do
      before { SiteSetting.allow_email_invites = false }

      it { is_expected.to fail_a_policy(:can_invite_owners) }
    end

    context "when everyone has joined or been invited since they were chosen" do
      let(:key_ids) { [clinic_key.id, ward_key.id] }

      before do
        Fabricate(:user, email: "it@clinic.example")
        Fabricate(:invite, email: "it@ward.example", invited_by: acting_user)
        ward_key.wait_for("it@ward.example", invited_by: acting_user)
      end

      it { is_expected.to fail_to_find_a_model(:invitees) }
    end

    context "when only some of them have joined since they were chosen" do
      before { Fabricate(:user, email: "it@ward.example") }

      it "invites the others" do
        expect(result).to run_successfully
        expect(Invite.pluck(:email)).to contain_exactly("it@clinic.example", "it@council.example")
      end
    end

    context "when Discourse won't accept an address part-way through" do
      before { ScreenedEmail.block("it@ward.example") }

      it { is_expected.to fail_with_an_invalid_model(:invite) }

      it "says whose it is, and what's wrong with it" do
        expect(result[:invitee].email).to eq("it@ward.example")
        expect(result[:invite].errors[:email]).to contain_exactly(I18n.t("user.email.blocked"))
      end

      it "doesn't invite anybody, even the ones before it" do
        expect(result[:index]).to be_positive
        expect(Invite.count).to eq(0)
        expect(DiscourseApim::Key.where.not(invited_email: nil)).to be_empty
        expect(UserHistory.where(custom_type: "apim_owner_invited")).to be_empty
        expect(Jobs::ProcessBulkInviteEmails.jobs).to be_empty
      end
    end

    context "with several customers" do
      it { is_expected.to run_successfully }

      it "sends each of them an invitation, all in one go" do
        expect { result }.to change { Jobs::ProcessBulkInviteEmails.jobs.size }.by(1)
        expect(Invite.pluck(:email)).to contain_exactly(
          "it@clinic.example",
          "it@ward.example",
          "it@council.example",
        )
        expect(Invite.all).to all(
          have_attributes(custom_message: "This is for your key", invited_by: acting_user),
        )
      end

      it "remembers who was invited to have each key, by whom and when" do
        freeze_time
        result

        expect(DiscourseApim::Key.pluck(:azure_id, :invited_email)).to contain_exactly(
          %w[free-clinic it@clinic.example],
          %w[free-ward it@ward.example],
          %w[free-council it@council.example],
        )
        expect(DiscourseApim::Key.all).to all(
          have_attributes(invited_by: acting_user, invited_at: eq_time(Time.now)),
        )
      end

      # Moderators can read the log, but might not be allowed to see email addresses
      it "logs each key, without anyone's email address" do
        result

        logs = UserHistory.where(custom_type: "apim_owner_invited")
        expect(logs.pluck(:details)).to contain_exactly(
          include("free-clinic"),
          include("free-ward"),
          include("free-council"),
        )
        expect(logs).to all(have_attributes(acting_user:, details: exclude("@")))
      end
    end

    context "when two keys are for the same person" do
      let(:key_ids) { [clinic_key.id, ward_key.id] }

      before { ward_key.update!(contact: "it@clinic.example") }

      it "sends them one invitation, for both keys" do
        result

        expect(Invite.sole.email).to eq("it@clinic.example")
        expect(DiscourseApim::Key.where(invited_email: "it@clinic.example")).to contain_exactly(
          clinic_key,
          ward_key,
        )
      end

      it "logs both keys" do
        result

        logs = UserHistory.where(custom_type: "apim_owner_invited")
        expect(logs.pluck(:details)).to contain_exactly(
          include("free-clinic"),
          include("free-ward"),
        )
      end
    end

    context "with the key IDs as text, which is how the page sends them" do
      let(:key_ids) { "#{clinic_key.id},#{ward_key.id}" }

      it "invites whoever those keys are for" do
        result

        expect(Invite.pluck(:email)).to contain_exactly("it@clinic.example", "it@ward.example")
      end
    end
  end
end
