# frozen_string_literal: true

require_relative "../../support/fake_azure"

RSpec.describe DiscourseApim::Key::MessageOwners do
  describe described_class::Contract, type: :model do
    it { is_expected.to validate_presence_of(:key_ids) }
    it { is_expected.to validate_presence_of(:title) }
    it { is_expected.to validate_presence_of(:message) }
  end

  describe ".call" do
    subject(:result) { described_class.call(params:, **dependencies) }

    # Discourse lets admins send something shorter
    fab!(:acting_user, :moderator)
    fab!(:jo) { Fabricate(:user, email: "jo@clinic.example") }
    fab!(:kim, :user)
    fab!(:ward) do
      Fabricate(:group, messageable_level: Group::ALIAS_LEVELS[:everyone], users: [kim])
    end

    let(:azure) { FakeAzure.new }
    let(:clinic_keys) { [key("free-clinic"), key("paid-clinic")] }
    let(:ward_key) { key("free-ward") }
    let(:params) { { key_ids:, title:, message: } }
    let(:key_ids) { [*clinic_keys, ward_key].map(&:id) }
    let(:title) { "Planned maintenance" }
    let(:message) { "Our API will be off on Sunday morning." }
    let(:dependencies) { { guardian: acting_user.guardian } }
    let(:jobs) { Jobs::DiscourseApim::MessageCustomer.jobs }

    before do
      set_up_apim
      moderators = Group::AUTO_GROUPS[:moderators].to_s
      SiteSetting.discourse_apim_dashboard_groups = moderators
      SiteSetting.discourse_apim_manager_groups = moderators
      %w[free paid].each { |product| azure.add_account("clinic", email: jo.email, product:) }
      azure.add_account("ward", email: "it@ward.example")
      sync
      ward_key.update!(group: ward)
    end

    context "when the contract isn't valid" do
      let(:title) { " " }

      it { is_expected.to fail_a_contract }
    end

    context "when they can change the dashboard, but aren't an admin or moderator" do
      fab!(:acting_user, :user)
      fab!(:team) { Fabricate(:group, users: [acting_user]) }

      before do
        SiteSetting.discourse_apim_dashboard_groups = team.id.to_s
        SiteSetting.discourse_apim_manager_groups = team.id.to_s
      end

      it "doesn't let them message lots of customers" do
        expect(acting_user.guardian.can_manage_apim?).to eq(true)
        expect(result).to fail_a_policy(:can_message_customers)
      end
    end

    context "when they're a moderator, but can only look at the dashboard" do
      before { SiteSetting.discourse_apim_manager_groups = Group::AUTO_GROUPS[:admins].to_s }

      it { is_expected.to fail_a_policy(:can_message_customers) }
    end

    context "when nobody can be messaged any more" do
      before { DiscourseApim::Key.update_all(user_id: nil, group_id: nil) }

      it { is_expected.to fail_to_find_a_model(:addressees) }
    end

    context "when the title is too short" do
      let(:title) { "A" }

      it "gives Discourse's own reason, and sends nothing" do
        expect(result).to fail_a_policy(:message_is_acceptable)
        expect(result["result.policy.message_is_acceptable"].reason).to eq(
          "Title is too short (minimum is 2 characters)",
        )
        expect(jobs).to be_empty
      end
    end

    context "when the message is too short" do
      let(:message) { "Back soon" }

      it "gives Discourse's own reason, and sends nothing" do
        expect(result).to fail_a_policy(:message_is_acceptable)
        expect(result["result.policy.message_is_acceptable"].reason).to eq(
          "Body is too short (minimum is 10 characters)",
        )
        expect(jobs).to be_empty
      end
    end

    context "when there's an API key in the title" do
      let(:title) { "Your key is #{azure.secret("free-clinic")}" }

      before { DiscourseApim::Fingerprints.new.update }

      it "says so, and keeps it out of the staff action log" do
        expect(result).to fail_a_policy(:message_is_acceptable)
        expect(result["result.policy.message_is_acceptable"].reason).to start_with(
          "There's an API key in your message",
        )
        expect(UserHistory.where(custom_type: "apim_customers_messaged")).to be_empty
      end
    end

    context "when there's an API key in the message" do
      let(:message) { "Please stop using #{azure.secret("free-clinic")} by Sunday." }

      before { DiscourseApim::Fingerprints.new.update }

      it "sends nothing, as customers would only get what was left" do
        expect(result).to fail_a_policy(:message_is_acceptable)
        expect(jobs).to be_empty
      end
    end

    context "when only some of them can still be messaged" do
      before { ward_key.update!(group: nil) }

      it "messages the others" do
        expect(result).to run_successfully
        expect(jobs.sole["args"].first).to include("key_ids" => match_array(clinic_keys.map(&:id)))
      end
    end

    context "with several customers" do
      it { is_expected.to run_successfully }

      it "sends each person or group one message, about all of their keys" do
        result

        expect(jobs.map { |job| job["args"].first }).to contain_exactly(
          include(
            "user_id" => acting_user.id,
            "key_ids" => match_array(clinic_keys.map(&:id)),
            "title" => "Planned maintenance",
            "message" => "Our API will be off on Sunday morning.",
          ),
          include(
            "user_id" => acting_user.id,
            "key_ids" => [ward_key.id],
            "title" => "Planned maintenance",
            "message" => "Our API will be off on Sunday morning.",
          ),
        )
      end

      it "logs it once, without anyone's email address" do
        result

        expect(UserHistory.where(custom_type: "apim_customers_messaged").sole).to have_attributes(
          acting_user:,
          details: "title: Planned maintenance\ncustomers: 2",
        )
      end
    end
  end
end
