# frozen_string_literal: true

require_relative "../../support/fake_azure"

RSpec.describe DiscourseApim::Key::GiveToInvitee do
  describe described_class::Contract, type: :model do
    it { is_expected.to allow_value(nil).for(:user_id) }
  end

  describe ".call" do
    subject(:result) { described_class.call(params:) }

    fab!(:invite) { Fabricate(:invite, email: "jo@clinic.example") }
    fab!(:kim_invite) { Fabricate(:invite, email: "kim@ward.example") }
    fab!(:kim) { Fabricate(:user, email: kim_invite.email) }

    let(:azure) { FakeAzure.new }
    let(:clinic_key) { key("free-clinic") }
    let(:ward_key) { key("free-ward") }
    let(:params) { { user_id: jo.id } }
    # Not a fab!, as Discourse won't invite anyone who already has an account
    let(:jo) { Fabricate(:user, email: invite.email) }

    before do
      set_up_apim
      %w[clinic ward].each { |name| azure.add_account(name, email: "it@#{name}.example") }
      sync
      clinic_key.update!(invited_email: invite.email, invited_by: invite.invited_by)
      ward_key.update!(invited_email: kim_invite.email, invited_by: kim_invite.invited_by)
    end

    context "when they haven't been invited to have a key" do
      let(:jo) { Fabricate(:user, email: "jo@elsewhere.example") }

      it "gives them nothing" do
        result

        expect(DiscourseApim::Key.owned_by(jo)).to be_empty
      end
    end

    context "when they haven't activated their account" do
      let(:jo) { Fabricate(:user, email: invite.email, active: false) }

      it "gives them nothing" do
        result

        expect(DiscourseApim::Key.owned_by(jo)).to be_empty
      end
    end

    context "when they only have a staged account" do
      let(:jo) { Fabricate(:staged, email: invite.email) }

      it "gives them nothing" do
        result

        expect(DiscourseApim::Key.owned_by(jo)).to be_empty
      end
    end

    context "when the invitation has run out" do
      before { invite.update!(expires_at: 1.day.ago) }

      it "gives them nothing" do
        result

        expect(DiscourseApim::Key.owned_by(jo)).to be_empty
      end
    end

    context "when the invitation has been withdrawn" do
      before { invite.trash! }

      it "gives them nothing" do
        result

        expect(DiscourseApim::Key.owned_by(jo)).to be_empty
      end
    end

    context "when it was withdrawn, and someone has since invited them for another reason" do
      before do
        invite.trash!
        sync
        Fabricate(:invite, email: invite.email)
      end

      it "gives them nothing" do
        result

        expect(DiscourseApim::Key.owned_by(jo)).to be_empty
      end
    end

    context "when it was withdrawn, but someone had invited them for another reason as well" do
      before do
        Fabricate(:invite, email: invite.email)
        invite.trash!
      end

      it "gives them nothing" do
        result

        expect(DiscourseApim::Key.owned_by(jo)).to be_empty
      end
    end

    context "when they've joined" do
      it { is_expected.to run_successfully }

      it "gives them their key, but not anybody else theirs" do
        result

        expect(clinic_key.reload).to have_attributes(user: jo, assigned: true)
        expect(ward_key.reload.user).to be_nil
      end

      it "tells them where to find it" do
        result

        notification = jo.notifications.sole
        expect(notification.notification_type).to eq(DiscourseApim::NOTIFICATION_TYPE)
        expect(notification.data_hash).to include(
          kind: "given",
          key_name: "Free",
          path: "/u/#{jo.username}/apim",
        )
      end

      it "logs it" do
        result

        expect(UserHistory.where(custom_type: "apim_key_assigned").sole).to have_attributes(
          acting_user: Discourse.system_user,
          details: include("free-clinic", jo.username),
        )
      end
    end

    context "when they were invited at an address that isn't their main one" do
      let(:jo) { Fabricate(:secondary_email, user: Fabricate(:user), email: invite.email).user }

      it "gives them their key" do
        expect { result }.to change { clinic_key.reload.user }.to(jo)
      end
    end

    context "when someone on the team was looking after the key" do
      fab!(:admin)

      # Saving it any other way would forget who was invited
      before { clinic_key.update_columns(user_id: admin.id) }

      it "gives it to them instead" do
        expect { result }.to change { clinic_key.reload.user }.from(admin).to(jo)
      end
    end

    context "when whoever was looking after the key now has that address as well" do
      fab!(:admin)

      let(:jo) { Fabricate(:secondary_email, user: admin, email: invite.email).user }

      before { clinic_key.update_columns(user_id: admin.id) }

      it "stops the key waiting, so that they're only told once" do
        expect { result }.to change { clinic_key.reload.invited_email }.to(nil)
      end
    end

    context "without a user_id" do
      let(:params) { {} }
      let!(:jo) { Fabricate(:user, email: invite.email) }

      it "gives everyone who's joined their keys" do
        result

        expect(clinic_key.reload.user).to eq(jo)
        expect(ward_key.reload.user).to eq(kim)
      end
    end

    context "when Discourse runs it, as someone logs in for the first time" do
      fab!(:other_invite) { Fabricate(:invite, email: invite.email) }

      let(:jo) { invite.redeem(email_token: invite.email_token) }

      before { ward_key.update!(invited_email: invite.email, invited_by: other_invite.invited_by) }

      # Discourse deletes any other invitations they had once they've accepted one
      it "gives them every key they were invited to have, whoever invited them" do
        jo.logged_in

        expect(DiscourseApim::Key.owned_by(jo)).to contain_exactly(clinic_key, ward_key)
        expect(
          jo.notifications.where(notification_type: DiscourseApim::NOTIFICATION_TYPE).count,
        ).to eq(2)
      end
    end
  end
end
