# frozen_string_literal: true

require_relative "../../support/fake_azure"

RSpec.describe Jobs::DiscourseApim::CheckKeys do
  subject(:job) { described_class.new }

  fab!(:team, :group)

  let(:azure) { FakeAzure.new }
  let(:message) do
    MessageBus.track_publish(DiscourseApim::Fingerprints::CHANNEL) { job.execute({}) }.sole
  end

  before do
    SiteSetting.discourse_apim_dashboard_groups = team.id.to_s
    set_up_apim
    azure.add_account("clinic", email: "it@clinic.example")
    sync
  end

  it "reads every key, then tells everyone who can see the dashboard" do
    expect(message.data).to eq(worked: true)
    expect(message.group_ids).to contain_exactly(Group::AUTO_GROUPS[:admins], team.id)
    expect(DiscourseApim::KeyGuard.find(azure.secret("free-clinic"))).to be_present
  end

  it "says if Azure isn't working" do
    azure.stubs(:show_api_keys).raises(DiscourseApim::AzureApim::Error.new("Azure is down"))

    expect(message.data).to eq(worked: false)
  end
end
