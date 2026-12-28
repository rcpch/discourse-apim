# frozen_string_literal: true

require_relative "../../support/fake_azure"

RSpec.describe DiscourseApim::Key::StartReplacement do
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

    context "when Azure won't show the new one" do
      before { azure.stubs(:show_api_keys).raises(DiscourseApim::AzureApim::Error.new("Not now")) }

      it { is_expected.to fail_to_find_a_model(:secrets) }

      it "passes on Azure's error" do
        expect(result["result.model.secrets"].exception).to be_a(DiscourseApim::AzureApim::Error)
      end

      it "doesn't start, or log that it has" do
        expect { result }.not_to change { clinic_key.reload.replacing_since }.from(nil)
        expect(UserHistory.where(custom_type: "apim_key_replacement_started")).to be_empty
      end
    end

    context "when they've already started" do
      before { clinic_key.update!(replacing_since: 1.day.ago) }

      it { is_expected.to run_successfully }

      it "gives them the same one, and keeps the date they started" do
        expect { result }.not_to change { clinic_key.reload.replacing_since }
        expect(result.secrets).to include(
          "secondaryKey" => azure.secret("free-clinic", "secondary", 0),
        )
      end
    end

    context "when your team wants the spare replaced first" do
      let(:params) { { key_id:, checked: } }
      let(:checked) { true }
      let(:notice) do
        clinic_key.notices.replacement_due.create!(
          reason: "Somebody could have seen both.",
          due_on: 1.week.from_now,
          new_spare: true,
          user: Fabricate(:admin),
        )
      end

      before { notice }

      it "gives them one that nobody's seen, and leaves theirs working" do
        expect(result).to run_successfully
        expect(azure.replaced).to eq([%w[free-clinic secondary]])
        expect(result.secrets).to eq(
          "primaryKey" => azure.secret("free-clinic", "primary", 0),
          "secondaryKey" => azure.secret("free-clinic", "secondary", 1),
        )
      end

      it "only does that once, as they might be using it by the next time" do
        result
        clinic_key.reload.update!(replacing_since: nil)
        described_class.call(params:, **dependencies)

        expect(azure.replaced.size).to eq(1)
        expect(notice.reload).to have_attributes(new_spare: false, resolved_at: nil)
      end

      it "leaves it if they've already been given it" do
        clinic_key.update!(replacing_since: 1.day.ago)
        result

        expect(azure.replaced).to be_empty
      end

      context "when they haven't checked which one they use" do
        let(:checked) { false }

        it "changes nothing, as it could be the spare" do
          expect(result).to fail_a_policy(:has_checked)
          expect(azure.replaced).to be_empty
          expect(clinic_key.reload.replacing_since).to be_nil
        end
      end

      context "when Azure won't replace it" do
        before { azure.stubs(:replace_key).raises(DiscourseApim::AzureApim::Error.new("Not now")) }

        it "doesn't give them the old one" do
          expect(result).to fail_with_exception(DiscourseApim::AzureApim::Error)
          expect(result.secrets).to be_nil
          expect(clinic_key.reload.replacing_since).to be_nil
          expect(notice.reload.new_spare).to eq(true)
        end
      end
    end

    context "when everything's ok" do
      it { is_expected.to run_successfully }

      it "gives them the spare" do
        expect(result.secrets).to include(
          "secondaryKey" => azure.secret("free-clinic", "secondary"),
        )
      end

      it "keeps the date, and which one they're using" do
        freeze_time
        result

        expect(clinic_key.reload).to have_attributes(
          replacing_since: eq_time(Time.now),
          active_slot: "primary",
        )
      end

      it "leaves both of them working" do
        expect { result }.not_to change { azure.replaced }.from([])
      end

      it "logs it" do
        result

        expect(
          UserHistory.where(custom_type: "apim_key_replacement_started").sole,
        ).to have_attributes(acting_user: jo, details: include("key: free-clinic"))
      end
    end
  end
end
