# frozen_string_literal: true

require_relative "../../../support/fake_azure"

RSpec.describe DiscourseApim::Key::Action::WithdrawInvite do
  describe ".call" do
    subject(:action) { described_class.call(key: clinic_key, guardian: acting_user.guardian) }

    fab!(:acting_user, :admin)
    fab!(:invite) { Fabricate(:invite, email: "jo@clinic.example") }
    fab!(:other_invite) { Fabricate(:invite, email: invite.email) }

    let(:azure) { FakeAzure.new }
    let(:clinic_key) { key("free-clinic") }
    let(:ward_key) { key("free-ward") }

    before do
      set_up_apim
      %w[clinic ward].each { |name| azure.add_account(name, email: "it@#{name}.example") }
      sync
      clinic_key.update!(invited_email: invite.email, invited_by: invite.invited_by)
    end

    it "withdraws the invitation, but not one from anybody else" do
      action

      expect(Invite.all).to contain_exactly(other_invite)
      expect(invite.reload.deleted_by).to eq(acting_user)
    end

    context "when the invitation is for another key as well" do
      before { ward_key.update!(invited_email: invite.email, invited_by: invite.invited_by) }

      it "leaves it alone" do
        expect { action }.not_to change { Invite.count }
      end
    end

    context "when someone else has invited them to have another key" do
      before { ward_key.update!(invited_email: invite.email, invited_by: other_invite.invited_by) }

      it "only withdraws the invitation for this key" do
        action

        expect(Invite.all).to contain_exactly(other_invite)
      end
    end

    context "when they've already accepted the invitation" do
      before { invite.update!(redemption_count: 1) }

      it "leaves it alone" do
        expect { action }.not_to change { Invite.count }
      end
    end
  end
end
