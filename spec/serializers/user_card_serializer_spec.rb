# frozen_string_literal: true

require_relative "../support/fake_azure"

RSpec.describe UserCardSerializer do
  let(:azure) { FakeAzure.new }

  fab!(:analyst, :user)
  fab!(:moderator)
  fab!(:customer) { Fabricate(:user, email: "jane@clinic.example") }

  before do
    set_up_apim
    SiteSetting.discourse_apim_dashboard_groups = Fabricate(:group, users: [analyst]).id.to_s
    azure.add_account("clinic", email: customer.email)
    sync
  end

  def card_for(user)
    described_class.new(customer, scope: Guardian.new(user), root: false).as_json
  end

  describe "#apim_customer" do
    it "has their keys" do
      json = card_for(analyst)

      expect(json[:apim_customer][:keys].sole).to include(reference: "free-clinic")
      expect(json.to_json).not_to include(azure.secret("free-clinic"))
    end

    it "is only for people who can see the dashboard" do
      [customer, moderator, nil].each do |user|
        expect(card_for(user)).not_to have_key(:apim_customer)
      end
    end
  end
end
