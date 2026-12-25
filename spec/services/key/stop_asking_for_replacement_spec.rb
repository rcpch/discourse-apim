# frozen_string_literal: true

require_relative "../../support/fake_azure"

RSpec.describe DiscourseApim::Key::StopAskingForReplacement do
  describe described_class::Contract, type: :model do
    it { is_expected.to validate_presence_of(:key_id) }
  end

  describe ".call" do
    subject(:result) { described_class.call(params:, **dependencies) }

    fab!(:acting_user, :admin)
    fab!(:jo) { Fabricate(:user, email: "jo@clinic.example") }

    let(:azure) { FakeAzure.new }
    let(:clinic_key) { key("free-clinic") }
    let(:params) { { key_id: } }
    let(:key_id) { clinic_key.id }
    let(:dependencies) { { guardian: acting_user.guardian } }

    before do
      set_up_apim
      azure.add_account("clinic", email: jo.email)
      sync
      clinic_key.notices.replacement_due.create!(
        reason: "It's an old one",
        due_on: 1.week.from_now,
        user: acting_user,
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

    context "when the key doesn't exist" do
      let(:key_id) { 0 }

      it { is_expected.to fail_to_find_a_model(:key) }
    end

    context "when they've just replaced it" do
      before { clinic_key.finish_replacing }

      it { is_expected.to fail_to_find_a_model(:replacement_request) }
    end

    context "when everything's ok" do
      it { is_expected.to run_successfully }

      it "stops asking them" do
        expect { result }.to change { clinic_key.reload.notice }.to(nil)
      end

      it "logs it" do
        result
        log = UserHistory.where(custom_type: "apim_key_replacement_request_withdrawn").sole

        expect(log).to have_attributes(acting_user:, details: include("free-clinic"))
      end

      it "tells its owner, as they've already been asked" do
        expect { result }.to change { Jobs::DiscourseApim::MessageOwner.jobs.size }.by(1)
        expect(Jobs::DiscourseApim::MessageOwner.jobs.last["args"].first).to include(
          "about" => "replacement_withdrawn",
          "key_id" => clinic_key.id,
        )
      end
    end
  end
end
