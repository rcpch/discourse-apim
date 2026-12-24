# frozen_string_literal: true

require_relative "../../support/fake_azure"

RSpec.describe DiscourseApim::Key::CancelInvite do
  describe described_class::Contract, type: :model do
    it { is_expected.to validate_presence_of(:key_id) }
  end

  describe ".call" do
    subject(:result) { described_class.call(params:, **dependencies) }

    fab!(:acting_user, :admin)
    fab!(:invite) { Fabricate(:invite, email: "jo@clinic.example") }

    let(:azure) { FakeAzure.new }
    let(:clinic_key) { key("free-clinic") }
    let(:params) { { key_id: } }
    let(:key_id) { clinic_key.id }
    let(:dependencies) { { guardian: acting_user.guardian } }

    before do
      set_up_apim
      azure.add_account("clinic", email: "it@clinic.example")
      sync
      clinic_key.update!(
        invited_email: invite.email,
        invited_by: invite.invited_by,
        invited_at: 1.day.ago,
      )
    end

    context "when the contract isn't valid" do
      let(:key_id) { nil }

      it { is_expected.to fail_a_contract }
    end

    context "when they can't change the dashboard" do
      fab!(:acting_user, :user)

      it { is_expected.to fail_a_policy(:can_manage_keys) }
    end

    context "when nobody's been invited to have the key" do
      before { clinic_key.update!(invited_email: nil, invited_by: nil, invited_at: nil) }

      it { is_expected.to fail_to_find_a_model(:key) }
    end

    context "when the invitation has run out" do
      before { invite.update!(expires_at: 1.day.ago) }

      it { is_expected.to fail_to_find_a_model(:key) }
    end

    context "when the key is waiting for someone" do
      it { is_expected.to run_successfully }

      it "withdraws the invitation" do
        expect { result }.to change { invite.reload.trashed? }.from(false).to(true)
      end

      it "stops the key waiting for them" do
        result

        expect(clinic_key.reload).to have_attributes(
          invited_email: nil,
          invited_by: nil,
          invited_at: nil,
        )
      end

      it "logs it" do
        result

        expect(
          UserHistory.where(custom_type: "apim_owner_invite_cancelled").sole,
        ).to have_attributes(acting_user:, details: include("free-clinic"))
      end
    end
  end
end
