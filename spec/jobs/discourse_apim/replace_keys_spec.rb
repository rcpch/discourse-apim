# frozen_string_literal: true

require_relative "../../support/fake_azure"

RSpec.describe Jobs::DiscourseApim::ReplaceKeys do
  describe "#execute" do
    subject(:execute) { described_class.new.execute(args) }

    fab!(:admin)
    fab!(:colleague, :admin)
    fab!(:team) { Fabricate(:group, users: [admin, colleague]) }

    let(:azure) { FakeAzure.new }
    let(:names) { %w[clinic council] }
    let(:args) do
      {
        user_id: admin.id,
        key_ids: names.map { |name| key("free-#{name}").id },
        reason: "They might not be safe.",
      }.with_indifferent_access
    end

    before do
      freeze_time Time.utc(2026, 12, 28, 14, 30)
      set_up_apim
      SiteSetting.discourse_apim_team_group = team.id
      [*names, "school"].each do |name|
        azure.add_account(name, email: "it@#{name}.example", created: "2025-03-01T09:00:00Z")
      end
      azure.record("free-school", 1.hour.ago, success: 5)
      sync
      DiscourseApim::Sync.stubs(:known_from).returns(Time.utc(2025, 6, 1))
    end

    it "replaces both of each key's values, and tells your team once" do
      execute

      expect(azure.replaced).to eq(
        names.flat_map { |name| [["free-#{name}", "secondary"], ["free-#{name}", "primary"]] },
      )
      expect(names.map { |name| key("free-#{name}").replaced_at }).to all(eq_time(Time.now))
      expect(colleague.notifications.sole.data_hash).to eq(
        "kind" => "team.replaced_unused",
        "count" => 2,
        "username" => admin.username,
        "path" => "/apim?show=replaced",
      )
    end

    it "updates any dashboards that are open" do
      expect(MessageBus.track_publish("/apim/dashboard") { execute }.size).to eq(1)
    end

    it "leaves any that have been used since" do
      key("free-council").update!(last_called_at: 1.minute.ago)
      execute

      expect(azure.replaced.map(&:first).uniq).to eq(["free-clinic"])
    end

    it "leaves them all if we can't tell what's being used any more" do
      freeze_time 3.hours.from_now
      execute

      expect(azure.replaced).to be_empty
      expect(colleague.notifications).to be_empty
    end

    it "only replaces each of them once, if it's tried again" do
      execute
      expect { described_class.new.execute(args) }.not_to change { azure.replaced.size }
    end

    it "stops if Azure does, so that Discourse tries the rest again later" do
      azure.stubs(:replace_key).with(sid: "free-clinic", slot: anything)
      azure
        .stubs(:replace_key)
        .with(sid: "free-council", slot: "secondary")
        .raises(DiscourseApim::AzureApim::Error.new("Not now"))

      expect { execute }.to raise_error(DiscourseApim::AzureApim::Error)
      expect(key("free-clinic").replaced_at).to be_present
      expect(key("free-council").replaced_at).to be_nil
      expect(colleague.notifications.sole.data_hash).to include("count" => 1)
    end

    it "does nothing if whoever chose to can't any more" do
      admin.revoke_admin!
      execute

      expect(azure.replaced).to be_empty
    end
  end
end
