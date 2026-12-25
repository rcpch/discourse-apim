# frozen_string_literal: true

require_relative "../support/fake_azure"

RSpec.describe DiscourseApim::KeySearchesController do
  let(:azure) { FakeAzure.new }
  let(:path) { "/apim/dashboard/key-searches.json" }
  let(:secret) { azure.secret("free-clinic") }

  fab!(:analyst, :user)
  fab!(:outsider, :user)
  fab!(:team) { Fabricate(:group, users: [analyst]) }

  before do
    SiteSetting.discourse_apim_dashboard_groups = team.id.to_s
    set_up_apim
    azure.add_account("clinic", email: "it@clinic.example")
    sync
    DiscourseApim::Fingerprints.new.update
  end

  describe "#create" do
    it "is only for people who can see the dashboard" do
      post path, params: { password: secret }
      expect(response.status).to eq(403)

      sign_in(outsider)
      post path, params: { password: secret }
      expect(response.status).to eq(404)
    end

    it "says whose key it is" do
      sign_in(analyst)
      post path, params: { password: secret }

      expect(response.status).to eq(200)
      expect(response.parsed_body).to include(
        "status" => "works",
        "key_id" => key("free-clinic").id,
        "customer" => "it@clinic.example",
      )
    end

    it "says when it's checking them all, and where to listen for the answer from" do
      Jobs.run_immediately!
      last_id = MessageBus.last_id(DiscourseApim::Fingerprints::CHANNEL)
      sign_in(analyst)
      post path, params: { password: "b" * 32 }

      expect(response.parsed_body).to eq(
        "status" => "checking",
        "key_id" => nil,
        "customer" => nil,
        "message_bus_last_id" => last_id,
      )
    end

    it "says what's wrong if it can't" do
      sign_in(analyst)
      post path
      expect(response.status).to eq(422)

      azure.stubs(:show_api_keys).raises(DiscourseApim::AzureApim::Error.new("Azure is down"))
      post path, params: { password: secret }
      expect(response.status).to eq(502)
    end

    it "never lets a key into Discourse's error log" do
      azure.stubs(:show_api_keys).raises(DiscourseApim::AzureApim::Error.new("Azure is down"))
      sign_in(analyst)
      post path, params: { password: secret }

      logged = Logster::Message.populate_from_env(request.env)
      expect(logged["params"]).to include("password" => "[redacted]")
      expect(logged.to_s).not_to include(secret)
    end

    it "stops anyone trying lots of them" do
      RateLimiter.enable
      sign_in(analyst)
      20.times { post path }
      expect(response.status).to eq(422)

      post path
      expect(response.status).to eq(429)
    end
  end
end
