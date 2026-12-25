# frozen_string_literal: true

require_relative "../../support/fake_azure"

RSpec.describe Jobs::DiscourseApim::RetireKeys do
  describe "#execute" do
    subject(:execute) { described_class.new.execute(args) }

    fab!(:admin)
    fab!(:colleague, :admin)
    fab!(:team) { Fabricate(:group, users: [admin, colleague]) }

    let(:azure) { FakeAzure.new }
    let(:names) { %w[clinic council ward] }
    # Discourse gives a job its arguments with string keys
    let(:args) do
      {
        user_id: admin.id,
        key_ids: names.map { |name| key("free-#{name}").id },
      }.with_indifferent_access
    end

    before do
      freeze_time Time.utc(2026, 12, 25, 14, 30)
      set_up_apim
      SiteSetting.discourse_apim_team_group = team.id
      [*names, "school"].each { |name| azure.add_account(name, email: "it@#{name}.example") }
      azure.record("free-school", 1.hour.ago, success: 5)
      sync
      names.each do |name|
        ask_if_needed(
          key("free-#{name}"),
          by: admin,
          email: "it@#{name}.example",
          due_on: Date.new(2026, 12, 20),
        )
      end
    end

    def states_in_azure
      names.map { |name| azure.subscriptions["free-#{name}"]["properties"]["state"] }
    end

    it "turns off each key, and tells your team once" do
      execute

      expect(states_in_azure).to eq(%w[suspended suspended suspended])
      expect(DiscourseApim::IdleCheck.all).to all(be_unanswered)
      expect(DiscourseApim::OwnerNotice.pluck(:user_id).uniq).to eq([admin.id])
      expect(colleague.notifications.sole.data_hash).to eq(
        "kind" => "team.retired",
        "count" => 3,
        "username" => admin.username,
        "path" => "/apim?show=suspended",
      )
    end

    it "updates any dashboards that are open" do
      messages = MessageBus.track_publish("/apim/dashboard") { execute }

      expect(messages.size).to eq(1)
    end

    it "leaves any that they've answered about since" do
      key("free-council").idle_check.resolve("kept")
      execute

      expect(states_in_azure).to eq(%w[suspended active suspended])
      expect(colleague.notifications.sole.data_hash).to include("count" => 2)
    end

    it "says nothing if there aren't any left to turn off" do
      DiscourseApim::IdleCheck.find_each { |idle_check| idle_check.resolve("kept") }
      messages = MessageBus.track_publish("/apim/dashboard") { execute }

      expect(messages).to be_empty
      expect(colleague.notifications).to be_empty
    end

    it "stops if Azure does, so that Discourse tries the rest again later" do
      azure
        .stubs(:change_subscription_state)
        .with(sid: "free-council", state: "suspended")
        .raises(DiscourseApim::AzureApim::Error.new("Not now"))
      azure.stubs(:change_subscription_state).with(sid: "free-clinic", state: "suspended")

      expect { execute }.to raise_error(DiscourseApim::AzureApim::Error)
      expect(names.map { |name| key("free-#{name}").state }).to eq(%w[suspended active active])
      expect(colleague.notifications.sole.data_hash).to include("count" => 1)
    end

    it "does nothing if whoever chose to can't any more" do
      admin.revoke_admin!
      execute

      expect(states_in_azure).to eq(%w[active active active])
    end
  end
end
