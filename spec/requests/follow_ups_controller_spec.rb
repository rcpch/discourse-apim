# frozen_string_literal: true

require_relative "../support/fake_azure"

RSpec.describe DiscourseApim::FollowUpsController do
  let(:azure) { FakeAzure.new }

  fab!(:admin)
  fab!(:analyst, :user)
  fab!(:colleague, :user)
  fab!(:customer) { Fabricate(:user, email: "customer@example.org") }
  fab!(:team) { Fabricate(:group, users: [analyst, colleague]) }

  before do
    freeze_time Time.utc(2026, 12, 22, 14, 30)
    set_up_apim
    SiteSetting.discourse_apim_dashboard_groups = team.id.to_s
    azure.add_account("customer", email: "customer@example.org")
    sync
    add_blocked("free-customer", 1, 5)
  end

  let(:path) { "/apim/follow-ups/#{key("free-customer").id}" }

  def add_note(**params)
    post "#{path}/notes.json", params: params
    response.parsed_body["notes"]
  end

  def list
    get "/apim/follow-ups.json"
    response.parsed_body
  end

  describe "#index" do
    it "is for people who can see the dashboard" do
      sign_in(analyst)
      get "/apim/follow-up"
      expect(response.status).to eq(200)
      expect(list["customers"].sole["key"]).to include("reference" => "free-customer")

      sign_in(customer)
      get "/apim/follow-up"
      expect(response.status).to eq(404)
      get "/apim/follow-ups.json"
      expect(response.status).to eq(404)
      add_note(text: "Hello")
      expect(response.status).to eq(404)
      put "#{path}/restore.json"
      expect(response.status).to eq(404)
      expect(DiscourseApim::Note.count).to eq(0)
    end
  end

  describe "#restore" do
    it "takes someone off the list for a while, with or without saying why" do
      sign_in(analyst)
      add_note(text: "", hide_for: "month")

      expect(list["customers"]).to be_empty
      expect(list["hidden"].sole).to include("hidden_until" => "2027-01-22")
      expect(list["can_manage"]).to eq(false)

      put "#{path}/restore.json"
      expect(response.parsed_body["customers"].size).to eq(1)
      expect(response.parsed_body["hidden"]).to be_empty
    end
  end

  describe "#add_note" do
    it "lets anyone on the team keep notes, which customers never see" do
      sign_in(analyst)
      add_note(text: "  Rang them  ")
      sign_in(colleague)
      notes = add_note(text: "They'll think about it")

      expect(notes.map { |note| note.values_at("text", "username", "can_remove") }).to eq(
        [
          ["They'll think about it", colleague.username, true],
          ["Rang them", analyst.username, false],
        ],
      )
      expect(list["customers"].sole["note"]).to include("text" => "They'll think about it")

      get "/apim/keys/#{key("free-customer").id}.json", params: { days: 30 }
      expect(response.parsed_body["notes"].size).to eq(2)
      sign_in(customer)
      get "/apim/keys/#{key("free-customer").id}.json", params: { days: 30 }
      expect(response.parsed_body).not_to include("notes", "can_message")
      get "/apim/keys.json", params: { username: customer.username }
      expect(response.body).not_to include("Rang them")
    end

    it "refuses notes with nothing in them, or far too much" do
      sign_in(analyst)
      add_note(text: "  ")
      expect(response.status).to eq(422)
      add_note(text: "a" * 5001, hide_for: "month")
      expect(response.status).to eq(422)

      expect(key("free-customer").follow_up_after).to be_nil
    end

    it "takes out any API key that gets pasted into a note" do
      key("free-customer").remember(azure.show_api_keys(sid: "free-customer"))
      sign_in(analyst)
      notes = add_note(text: "They sent #{azure.secret("free-customer")} by mistake")

      expect(notes.sole["text"]).to eq("They sent [API key removed] by mistake")
    end

    it "forgets notes along with the key" do
      sign_in(analyst)
      add_note(text: "Rang them")
      azure.add_account("other", email: "other@example.org")
      azure.subscriptions.delete("free-customer")
      sync

      expect(DiscourseApim::Note.count).to eq(0)
    end
  end

  describe "#remove_note" do
    it "only lets people delete their own notes, unless they manage the dashboard" do
      sign_in(analyst)
      note = add_note(text: "Rang them").sole
      sign_in(colleague)
      delete "#{path}/notes/#{note["id"]}.json"
      expect(response.status).to eq(403)

      sign_in(admin)
      delete "#{path}/notes/#{note["id"]}.json"
      expect(response.parsed_body["notes"]).to be_empty
    end

    it "keeps a record of messages, even if whoever sent one tries to delete it" do
      message =
        key("free-customer").notes.create!(
          user: admin,
          text: "Planned maintenance",
          topic: Fabricate(:private_message_topic, user: admin),
        )

      sign_in(admin)
      delete "#{path}/notes/#{message.id}.json"

      expect(response.status).to eq(403)
      expect(DiscourseApim::Note.exists?(message.id)).to eq(true)
    end
  end
end
