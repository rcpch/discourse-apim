# frozen_string_literal: true

require_relative "../support/fake_azure"

RSpec.describe TopicViewSerializer do
  let(:azure) { FakeAzure.new }

  fab!(:analyst, :user)
  fab!(:moderator)
  fab!(:customer) { Fabricate(:user, email: "jane@clinic.example") }
  fab!(:topic) { Fabricate(:topic, user: customer) }

  before do
    set_up_apim
    SiteSetting.discourse_apim_dashboard_groups = Fabricate(:group, users: [analyst]).id.to_s
    azure.add_account("clinic", email: customer.email)
    sync
  end

  def topic_for(user)
    described_class.new(TopicView.new(topic, user), scope: Guardian.new(user), root: false).as_json
  end

  describe "#apim_customer" do
    it "has the keys of whoever started it" do
      json = topic_for(analyst)

      expect(json[:apim_customer]).to include(likely: false, can_manage: false)
      expect(json[:apim_customer][:keys].sole).to include(reference: "free-clinic")
      expect(json.to_json).not_to include(azure.secret("free-clinic"))
    end

    it "is only for people who can see the dashboard" do
      [customer, moderator, nil].each do |user|
        expect(topic_for(user)).not_to have_key(:apim_customer)
      end
    end
  end
end
