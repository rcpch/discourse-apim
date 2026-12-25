# frozen_string_literal: true

require_relative "../support/fake_azure"

RSpec.describe DiscourseApim::UnusedKeysController do
  fab!(:admin)

  let(:azure) { FakeAzure.new }
  let(:clinic_key) { key("free-clinic") }
  let(:spare_key) { key("free-spare") }
  let(:token) { SecureRandom.hex(32) }
  let(:path) { "/apim/unused-keys/#{token}" }

  before do
    freeze_time Time.utc(2026, 12, 25, 14, 30)
    set_up_apim
    %w[clinic spare].each { |name| azure.add_account(name, email: "it@clinic.example") }
    sync
    [clinic_key, spare_key].each do |key|
      ask_if_needed(key, by: admin, email: "it@clinic.example", due_on: "2027-01-22", token:)
    end
  end

  def page
    Nokogiri.HTML5(response.body).at_css(".apim-unused-keys")
  end

  def outcomes
    [clinic_key, spare_key].map { |key| key.reload.idle_check.outcome }
  end

  describe "#show" do
    it "asks about each key, and changes nothing" do
      expect { get path }.not_to change { outcomes }

      expect(response.status).to eq(200)
      expect(response.headers["Referrer-Policy"]).to eq("no-referrer")
      expect(page.css("section").size).to eq(2)
      expect(page.text).to include("Free, for Growth API", "Please tell us by 22 January 2027")
      expect(page.css("button").map(&:text)).to eq(["Yes, keep it on", "No, turn it off"] * 2)
    end

    it "works on a site where everything else needs a login" do
      SiteSetting.login_required = true
      get path

      expect(response.status).to eq(200)
    end

    it "needs a valid link" do
      get "/apim/unused-keys/nonsense"

      expect(response.status).to eq(404)
    end

    it "says so if your team has turned a key off for another reason" do
      clinic_key.update!(state: "suspended")
      spare_key.destroy!
      get path

      expect(page.text).to include("This key has been turned off. If you think that's wrong")
      expect(page.at_css("button")).to be_nil
    end
  end

  describe "#update" do
    def answer(needed, key: clinic_key)
      post path, params: { key_id: key.id, needed: }
    end

    it "keeps a key, without answering about any others" do
      answer(true)

      expect(response.status).to eq(200)
      expect(page.text).to include("We've saved your answer.", "This key is staying on")
      expect(outcomes).to eq(["kept", nil])
    end

    it "turns a key off, and back on if they need it after all" do
      answer(false)
      expect(page.css("button").first.text).to eq("Turn it back on")
      expect(clinic_key.reload.state).to eq("suspended")

      answer(true)
      expect(page.text).to include("This key is staying on")
      expect(clinic_key.reload.state).to eq("active")
    end

    it "only changes keys that they were asked about" do
      azure.add_account("ward", email: "it@ward.example")
      sync
      ask_if_needed(key("free-ward"), by: admin, email: "it@ward.example")

      expect { answer(false, key: key("free-ward")) }.not_to change { azure.subscriptions.deep_dup }
      expect(page.text).not_to include("We've saved your answer.")
    end

    it "says how it is now if a colleague's already answered" do
      clinic_key.idle_check.resolve("kept")
      answer(false)

      expect(response.status).to eq(200)
      expect(page.text).to include("This key is staying on")
      expect(page.text).not_to include("We've saved your answer.")
      expect(clinic_key.reload.state).to eq("active")
    end

    it "asks them to try again if Azure doesn't answer" do
      azure.stubs(:change_subscription_state).raises(DiscourseApim::AzureApim::Error.new("Not now"))
      answer(false)

      expect(response.status).to eq(502)
      expect(page.at_css("[role=alert]").text).to include("Please try again in a few minutes.")
      expect(outcomes).to eq([nil, nil])
    end

    it "needs a valid link" do
      post "/apim/unused-keys/nonsense", params: { key_id: clinic_key.id, needed: false }

      expect(response.status).to eq(404)
      expect(clinic_key.reload.state).to eq("active")
    end

    it "stops anyone trying over and over" do
      RateLimiter.enable
      20.times { answer(true) }
      expect(response.status).to eq(200)

      answer(true)
      expect(response.status).to eq(429)
    end
  end
end
