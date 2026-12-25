# frozen_string_literal: true

require_relative "../../support/fake_azure"

RSpec.describe DiscourseApim::Recipient::AddMailbox do
  describe described_class::Contract, type: :model do
    subject(:contract) { described_class.new(email: " Team@Clinic.example\n") }

    it { is_expected.to validate_presence_of(:email) }

    it "takes off any spaces and capitals" do
      contract.valid?
      expect(contract.email).to eq("team@clinic.example")
    end
  end

  describe ".call" do
    subject(:result) { described_class.call(params:, **dependencies) }

    fab!(:acting_user, :user)
    fab!(:group) { Fabricate(:group, users: [acting_user]) }

    let(:azure) { FakeAzure.new }
    let(:params) { { email: } }
    let(:email) { "team@clinic.example" }
    let(:owner) { group }
    let(:dependencies) { { guardian: acting_user.guardian, owner: } }
    let(:mailboxes) { DiscourseApim::Recipient.for_owner(group).mailboxes }
    let(:confirmations) { Jobs::DiscourseApim::SendMailboxConfirmation.jobs }

    before { set_up_apim }

    def add_mailbox(email, **details)
      mailboxes.create!(email:, frequency: "weekly", **details)
    end

    context "when the contract isn't valid" do
      let(:email) { " " }

      it { is_expected.to fail_a_contract }
    end

    context "when it's for a person's keys" do
      let(:owner) { acting_user }

      it { is_expected.to fail_a_policy(:can_manage_group) }
    end

    context "when they aren't in the group" do
      fab!(:group)

      it { is_expected.to fail_a_policy(:can_manage_group) }
    end

    context "when it's up to the group's owners" do
      before { group.add_owner(Fabricate(:user)) }

      it { is_expected.to fail_a_policy(:can_manage_group) }
    end

    context "when the group has as many as it can" do
      before { 5.times { |number| add_mailbox("team#{number}@clinic.example") } }

      it { is_expected.to fail_a_policy(:has_room) }

      context "when this is one of them" do
        let(:email) { "team0@clinic.example" }

        it { is_expected.to run_successfully }
      end
    end

    context "when it isn't an email address" do
      let(:email) { "nonsense" }

      it { is_expected.to fail_with_an_invalid_model(:mailbox) }

      it "doesn't add it, or send anything" do
        expect { result }.not_to change { mailboxes.count }
        expect(confirmations).to be_empty
      end
    end

    context "when everything's ok" do
      it { is_expected.to run_successfully }

      it "adds it, to wait for somebody there to agree" do
        result

        expect(mailboxes.sole).to have_attributes(
          email: "team@clinic.example",
          frequency: "monthly",
          invited_by_id: acting_user.id,
          confirmed_at: nil,
        )
      end

      it "asks them to" do
        result

        expect(confirmations.sole["args"].first).to include("recipient_id" => mailboxes.sole.id)
      end
    end

    context "when they've been asked, but haven't agreed yet" do
      let!(:mailbox) { add_mailbox(email) }

      it { is_expected.to run_successfully }

      it "asks them again, without adding another" do
        expect { result }.not_to change { mailboxes.reload.to_a }.from([mailbox])
        expect(confirmations.sole["args"].first).to include("recipient_id" => mailbox.id)
      end
    end

    context "when they've already agreed" do
      before { add_mailbox(email, confirmed_at: 1.day.ago) }

      it { is_expected.to run_successfully }

      it "doesn't ask them again" do
        expect { result }.not_to change { mailboxes.count }
        expect(confirmations).to be_empty
      end
    end
  end
end
