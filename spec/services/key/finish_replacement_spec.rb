# frozen_string_literal: true

require_relative "../../support/fake_azure"

RSpec.describe DiscourseApim::Key::FinishReplacement do
  describe described_class::Contract, type: :model do
    it { is_expected.to validate_presence_of(:key_id) }
  end

  describe ".call" do
    subject(:result) { described_class.call(params:, **dependencies) }

    fab!(:jo) { Fabricate(:user, email: "jo@clinic.example") }
    fab!(:acting_user) { jo }

    let(:azure) { FakeAzure.new }
    let(:clinic_key) { key("free-clinic") }
    let(:params) { { key_id: } }
    let(:key_id) { clinic_key.id }
    let(:dependencies) { { guardian: acting_user.guardian } }

    before do
      set_up_apim
      azure.add_account("clinic", email: jo.email)
      sync
      DiscourseApim::Fingerprints.new.update
      clinic_key.update!(replacing_since: 1.day.ago)
    end

    context "when the contract isn't valid" do
      let(:key_id) { nil }

      it { is_expected.to fail_a_contract }
    end

    context "when the key doesn't exist" do
      let(:key_id) { 0 }

      it { is_expected.to fail_to_find_a_model(:key) }
    end

    context "when it's somebody else's" do
      fab!(:acting_user, :admin)

      it { is_expected.to fail_a_policy(:can_see_key) }
    end

    context "when it's their group's, and that's up to its owners" do
      fab!(:acting_user, :user)
      fab!(:group) { Fabricate(:group, users: [acting_user]).tap { |group| group.add_owner(jo) } }

      before { clinic_key.update!(user: nil, group:, assigned: true) }

      it { is_expected.to fail_a_policy(:can_manage_key) }
    end

    context "when it's been turned off" do
      before { clinic_key.update!(state: "suspended") }

      it { is_expected.to fail_a_policy(:key_is_working) }
    end

    context "when they haven't been given a new one" do
      before { clinic_key.update!(replacing_since: nil) }

      it { is_expected.to fail_a_policy(:has_new_one) }

      it "leaves the old one working" do
        expect { result }.not_to change { azure.replaced }.from([])
      end
    end

    context "when Azure won't turn off the old one" do
      before { azure.stubs(:replace_key).raises(DiscourseApim::AzureApim::Error.new("Not now")) }

      it { is_expected.to fail_with_exception(DiscourseApim::AzureApim::Error) }

      it "changes and logs nothing" do
        expect { result }.not_to change { clinic_key.reload.attributes }
        expect(UserHistory.where(custom_type: "apim_key_replaced")).to be_empty
      end
    end

    context "when everything's ok" do
      it { is_expected.to run_successfully }

      it "turns off the old one, and not the new one" do
        expect { result }.to change { azure.replaced }.to([%w[free-clinic primary]])
      end

      it "switches to the new one" do
        result

        expect(clinic_key.reload).to have_attributes(
          active_slot: "secondary",
          replacing_since: nil,
          fingerprints: [DiscourseApim::Fingerprints.of(azure.secret("free-clinic", "secondary"))],
          fingerprinted_at: nil,
        )
      end

      it "logs which one it turned off" do
        result

        expect(UserHistory.where(custom_type: "apim_key_replaced").sole).to have_attributes(
          acting_user: jo,
          details: include("key: free-clinic").and(include("turned_off: primary")),
        )
      end

      it "tells the team" do
        colleague = Fabricate(:admin)
        SiteSetting.discourse_apim_team_group = Fabricate(:group, users: [colleague]).id
        result

        expect(colleague.notifications.sole.data_hash).to include(
          "kind" => "team.replaced_by",
          "username" => jo.username,
        )
      end
    end

    context "when they were using the second one" do
      before { clinic_key.update!(active_slot: "secondary") }

      it "turns that off, and goes back to the first" do
        expect { result }.to change { azure.replaced }.to([%w[free-clinic secondary]])
        expect(clinic_key.reload.active_slot).to eq("primary")
        expect(UserHistory.where(custom_type: "apim_key_replaced").sole.details).to include(
          "turned_off: secondary",
        )
      end
    end

    context "when your team had asked them to" do
      before do
        clinic_key.notices.replacement_due.create!(
          reason: "It's an old one",
          due_on: 1.week.from_now,
          user: Fabricate(:admin),
        )
      end

      it "stops asking" do
        expect { result }.to change { clinic_key.notices.open.count }.from(1).to(0)
      end
    end
  end
end
