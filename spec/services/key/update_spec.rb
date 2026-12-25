# frozen_string_literal: true

require_relative "../../support/fake_azure"

RSpec.describe DiscourseApim::Key::Update do
  describe described_class::Contract, type: :model do
    subject(:contract) { described_class.new(organisation: " Northshire Clinic\n", purpose: " ") }

    it { is_expected.to validate_presence_of(:key_id) }

    it "takes any spaces off the details, and only has the ones it was given" do
      contract.valid?
      expect(contract.details).to eq(organisation: "Northshire Clinic", purpose: nil)
    end
  end

  describe ".call" do
    subject(:result) { described_class.call(params:, **dependencies) }

    fab!(:acting_user, :admin)
    fab!(:jo) { Fabricate(:user, email: "jo@clinic.example") }
    fab!(:kim, :user)
    fab!(:group) { Fabricate(:group, name: "Northshire") }

    let(:azure) { FakeAzure.new }
    let(:customer_key) { key("free-clinic") }
    let(:params) { { key_id:, **changes } }
    let(:key_id) { customer_key.id }
    let(:changes) { { purpose: "Charts" } }
    let(:dependencies) { { guardian: acting_user.guardian } }
    let(:logs) { UserHistory.where("custom_type LIKE 'apim_%'") }

    before do
      set_up_apim
      azure.add_account("clinic", email: jo.email)
      azure.add_account("ward", email: "it@ward.example")
      sync
    end

    context "when the contract isn't valid" do
      let(:key_id) { nil }

      it { is_expected.to fail_a_contract }
    end

    context "when they can't change the dashboard" do
      fab!(:acting_user, :user)

      it { is_expected.to fail_a_policy(:can_manage_keys) }
    end

    context "when the key doesn't exist" do
      let(:key_id) { 0 }

      it { is_expected.to fail_to_find_a_model(:key) }
    end

    context "when the new owner doesn't exist" do
      let(:changes) { { owner: "nobody-we-know" } }

      it { is_expected.to fail_a_policy(:owner_can_have_keys) }

      it "leaves it with whoever has it" do
        expect { result }.not_to change { customer_key.reload.attributes }
      end
    end

    context "when the new owner is an automatic group" do
      let(:changes) { { owner: "trust_level_0" } }

      it { is_expected.to fail_a_policy(:owner_can_have_keys) }
    end

    context "when a detail isn't valid" do
      let(:changes) { { arrangement: "barter", purpose: "Charts" } }

      it { is_expected.to fail_with_an_invalid_model(:key) }

      it "changes and logs nothing" do
        expect { result }.not_to change { customer_key.reload.attributes }
        expect(logs).to be_empty
      end
    end

    context "when somebody's been invited to have it" do
      fab!(:invite) { Fabricate(:invite, email: "sam@ward.example") }

      let(:customer_key) { key("free-ward") }
      let(:changes) { { owner: kim.username } }

      before { customer_key.wait_for(invite.email, invited_by: invite.invited_by) }

      it "withdraws the invitation when it goes to somebody else" do
        result

        expect(invite.reload).to be_trashed
        expect(customer_key.reload).to have_attributes(user: kim, invited_email: nil)
      end

      context "when a detail isn't valid" do
        let(:changes) { { owner: kim.username, arrangement: "barter" } }

        it "keeps the invitation, and who it's for" do
          expect(result).to fail_with_an_invalid_model(:key)
          expect(invite.reload).not_to be_trashed
          expect(customer_key.reload).to have_attributes(owner: nil, invited_email: invite.email)
        end
      end

      context "when the owner isn't changing" do
        let(:changes) { { owner: "", purpose: "Charts" } }

        it "keeps the invitation" do
          result

          expect(invite.reload).not_to be_trashed
          expect(customer_key.reload).to have_attributes(
            invited_email: invite.email,
            purpose: "Charts",
          )
        end
      end
    end

    context "without an owner" do
      it { is_expected.to run_successfully }

      it "leaves it with whoever has it" do
        result

        expect(customer_key.reload).to have_attributes(user: jo, assigned: false)
        expect(logs).to be_empty
      end
    end

    context "when the owner's the same as now" do
      let(:changes) { { owner: jo.username } }

      it { is_expected.to run_successfully }

      it "carries on matching it by email address, and doesn't log anything" do
        result

        expect(customer_key.reload).to have_attributes(user: jo, assigned: false)
        expect(logs).to be_empty
      end
    end

    context "when the owner's blank" do
      let(:changes) { { owner: " " } }

      before { customer_key.update!(user: kim, assigned: true) }

      it { is_expected.to run_successfully }

      it "takes it away from them, to be matched by email address again" do
        result

        expect(customer_key.reload).to have_attributes(owner: nil, assigned: false)
        expect(logs.pluck(:custom_type)).to contain_exactly("apim_key_assigned")
      end
    end

    context "when the new owner is a person" do
      let(:changes) { { owner: " #{kim.username} " } }

      it { is_expected.to run_successfully }

      it "gives it to them" do
        result

        expect(customer_key.reload).to have_attributes(user: kim, group: nil, assigned: true)
      end

      it "logs that, and nothing else" do
        result

        expect(logs.sole).to have_attributes(
          custom_type: "apim_key_assigned",
          acting_user:,
          details: include("key: free-clinic").and(include("owner: #{kim.username}")),
        )
      end
    end

    context "when the new owner is a group" do
      let(:changes) { { owner: "northshire" } }

      it { is_expected.to run_successfully }

      it "gives it to all of them, instead of to one person" do
        result

        expect(customer_key.reload).to have_attributes(user: nil, group:, assigned: true)
        expect(logs.sole).to have_attributes(
          custom_type: "apim_key_assigned",
          details: include("owner: Northshire"),
        )
      end
    end

    context "when there are only some details" do
      let(:changes) { { organisation: " Northshire Clinic ", contact: "" } }

      before { customer_key.update!(purpose: "Charts", contact: "it@clinic.example") }

      it { is_expected.to run_successfully }

      it "changes those, clears blank ones and leaves the rest" do
        result

        expect(customer_key.reload).to have_attributes(
          organisation: "Northshire Clinic",
          contact: nil,
          purpose: "Charts",
        )
        expect(logs).to be_empty
      end
    end

    context "when the guide has more than a number in it" do
      let(:changes) { { guide_calls_per_month: "10,000" } }

      it { is_expected.to fail_with_an_invalid_model(:key) }
    end

    context "when the guide changes" do
      let(:changes) { { guide_calls_per_month: "5000", arrangement: "free" } }

      before { customer_key.update!(arrangement: "free") }

      it "logs that, and nothing else" do
        expect { result }.to change { customer_key.reload.guide_calls_per_month }.to(5000)
        expect(logs.sole).to have_attributes(
          custom_type: "apim_guide_changed",
          acting_user:,
          details: include("guide_calls_per_month: 5000"),
        )
      end
    end

    context "when what's been agreed changes" do
      let(:changes) { { guide_calls_per_month: "5000", arrangement: "paying" } }

      before { customer_key.update!(guide_calls_per_month: 5000) }

      it "logs that, and nothing else" do
        expect { result }.to change { customer_key.reload.arrangement }.to("paying")
        expect(logs.sole).to have_attributes(
          custom_type: "apim_arrangement_changed",
          acting_user:,
          details: include("arrangement: paying"),
        )
      end
    end
  end
end
