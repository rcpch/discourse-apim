# frozen_string_literal: true

require_relative "../../support/fake_azure"

RSpec.describe DiscourseApim::Key::AddNote do
  describe described_class::Contract, type: :model do
    subject(:contract) { described_class.new(text: "  Call them back \n") }

    it { is_expected.to validate_presence_of(:key_id) }

    it do
      is_expected.to validate_inclusion_of(:hide_for).in_array(%w[month quarter year]).allow_blank
    end

    it "takes any spaces off the note" do
      contract.valid?
      expect(contract.text).to eq("Call them back")
    end
  end

  describe ".call" do
    subject(:result) { described_class.call(params:, **dependencies) }

    fab!(:acting_user, :user)
    fab!(:dashboard_group) { Fabricate(:group, users: [acting_user]) }

    let(:azure) { FakeAzure.new }
    let(:clinic_key) { key("free-clinic") }
    let(:params) { { key_id:, text:, hide_for: } }
    let(:key_id) { clinic_key.id }
    let(:text) { "They're moving to a new system" }
    let(:hide_for) { nil }
    let(:dependencies) { { guardian: acting_user.guardian } }

    before do
      set_up_apim
      SiteSetting.discourse_apim_dashboard_groups = dashboard_group.id.to_s
      azure.add_account("clinic", email: "it@clinic.example")
      sync
    end

    context "when the contract isn't valid" do
      let(:hide_for) { "ever" }

      it { is_expected.to fail_a_contract }
    end

    context "when they can't see the dashboard" do
      fab!(:dashboard_group, :group)

      it { is_expected.to fail_a_policy(:can_see_dashboard) }
    end

    context "when the key doesn't exist" do
      let(:key_id) { 0 }

      it { is_expected.to fail_to_find_a_model(:key) }
    end

    context "when there's nothing in the note" do
      let(:text) { " " }

      it { is_expected.to fail_with_an_invalid_model(:note) }

      it "doesn't keep it" do
        expect { result }.not_to change { DiscourseApim::Note.count }
      end
    end

    context "when everything's ok" do
      it { is_expected.to run_successfully }

      it "keeps the note, and who wrote it" do
        result

        expect(clinic_key.notes.sole).to have_attributes(
          text: "They're moving to a new system",
          user: acting_user,
          hide_until: nil,
        )
      end

      it "leaves them on the list of people to contact" do
        expect { result }.not_to change { clinic_key.reload.follow_up_after }.from(nil)
      end
    end

    context "when they don't want to see them for a while" do
      let(:text) { "" }
      let(:hide_for) { "quarter" }

      before { freeze_time Time.utc(2026, 3, 10, 12) }

      it { is_expected.to run_successfully }

      it "takes them off the list until then, with or without a note" do
        result

        expect(clinic_key.reload.follow_up_after).to eq(Date.new(2026, 6, 10))
        expect(clinic_key.notes.sole).to have_attributes(
          text: "",
          hide_until: Date.new(2026, 6, 10),
        )
      end
    end
  end
end
