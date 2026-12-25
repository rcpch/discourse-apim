# frozen_string_literal: true

require_relative "../support/fake_azure"

RSpec.describe DiscourseApim::IdleChecksController do
  fab!(:admin) { Fabricate(:admin, email: "sam@team.example") }
  # Can turn a customer's key off, but not message lots of them
  fab!(:manager) { Fabricate(:user, email: "alex@team.example") }
  fab!(:analyst) { Fabricate(:user, email: "chris@team.example") }
  fab!(:managers) { Fabricate(:group, users: [manager]) }
  fab!(:team) { Fabricate(:group, users: [manager, analyst]) }
  fab!(:jo) { Fabricate(:user, email: "jo@clinic.example") }

  let(:azure) { FakeAzure.new }
  let(:clinic_key) { key("free-clinic") }
  let(:council_key) { key("free-council") }

  before do
    freeze_time Time.utc(2026, 12, 25, 14, 30)
    set_up_apim
    SiteSetting.discourse_apim_dashboard_groups = team.id.to_s
    SiteSetting.discourse_apim_manager_groups = managers.id.to_s
    azure.add_account("clinic", email: jo.email)
    azure.add_account("council", email: "it@council.example")
    azure.add_account("school", email: "it@school.example")
    azure.record("free-school", 1.hour.ago, success: 5)
    sync
  end

  def expect_error(status, text = nil)
    expect(response.status).to eq(status)
    expect(response.parsed_body["errors"].join).to include(text) if text
  end

  describe "#create" do
    let(:path) { "/apim/dashboard/idle-checks.json" }
    let(:params) do
      { key_ids: [clinic_key.id, council_key.id].join(","), due_on: "2027-01-22", message: "" }
    end

    it "is only for people who can message customers" do
      post path, params: params
      expect_error(403)

      { jo => 404, analyst => 403, manager => 403 }.each do |user, status|
        sign_in(user)
        post path, params: params
        expect_error(status)
      end

      expect(DiscourseApim::IdleCheck.count).to eq(0)
    end

    it "asks, and says how each key is now" do
      sign_in(admin)
      post path, params: params

      expect(response.status).to eq(201)
      expect(response.parsed_body["keys"]).to contain_exactly(
        include(
          "id" => clinic_key.id,
          "unused" => nil,
          "idle_check" =>
            include("state" => "waiting", "due_on" => "2027-01-22", "username" => admin.username),
        ),
        include("id" => council_key.id, "idle_check" => include("state" => "waiting")),
      )
    end

    it "says what's wrong if it can't" do
      sign_in(admin)
      post path, params: { **params, due_on: "2026-12-25" }
      expect_error(422, "Due on must be greater than 2026-12-25")

      post path, params: { **params, key_ids: key("free-school").id }
      expect_error(422, "Somebody has used these keys, or been asked about them, since")

      freeze_time 3.hours.from_now
      post path, params: params
      expect_error(422, "We can't tell which keys are being used at the moment.")
    end
  end

  describe "#update" do
    let(:path) { "/apim/keys/#{clinic_key.id}/idle-check.json" }
    let(:idle_check) { ask_if_needed(clinic_key, by: admin) }

    before { idle_check }

    it "is only for whoever can change the key" do
      put path, params: { needed: true }
      expect_error(403)

      sign_in(Fabricate(:user))
      put path, params: { needed: true }
      expect_error(404)
      put "/apim/keys/#{council_key.id}/idle-check.json", params: { needed: true }
      expect_error(404)

      expect(idle_check.reload).to be_waiting
    end

    it "is only for a group's owners, if it has any" do
      ward = Fabricate(:group, users: [jo])
      owner = Fabricate(:user).tap { |user| ward.add_owner(user) }
      clinic_key.update!(user: nil, group: ward)

      sign_in(jo)
      put path, params: { needed: false }
      expect_error(404)

      sign_in(owner)
      put path, params: { needed: false }
      expect(response.status).to eq(200)
    end

    it "keeps the key if they still need it" do
      sign_in(jo)
      put path, params: { needed: true }

      expect(response.status).to eq(200)
      expect(idle_check.reload).to be_kept
      expect(clinic_key.reload).to be_active
    end

    it "turns the key off if they don't, and back on if they do after all" do
      sign_in(jo)
      put path, params: { needed: false }
      expect(response.status).to eq(200)
      expect(clinic_key.reload.state).to eq("suspended")

      put path, params: { needed: true }
      expect(response.status).to eq(200)
      expect(clinic_key.reload.state).to eq("active")
    end

    it "only lets your team say that nobody answered" do
      sign_in(jo)
      put path, params: { needed: false, unanswered: true, options: { unanswered: true } }

      expect(idle_check.reload).to be_declined
    end

    it "keeps the key unless they've clearly said no" do
      sign_in(jo)
      put path
      expect(response.status).to eq(400)

      put path, params: { needed: "maybe" }
      expect(idle_check.reload).to be_kept
    end

    it "says what's wrong if it can't" do
      sign_in(jo)
      azure.stubs(:change_subscription_state).raises(DiscourseApim::AzureApim::Error.new("Not now"))
      put path, params: { needed: false }
      expect_error(502)

      idle_check.resolve("kept")
      [true, false].each do |needed|
        put path, params: { needed: }
        expect_error(422, "Somebody has already answered this, or used the key since we asked.")
      end
    end
  end

  describe "#retire_unanswered" do
    let(:path) { "/apim/dashboard/idle-checks/retire.json" }
    let(:params) { { key_ids: [clinic_key.id, council_key.id].join(",") } }

    before do
      ask_if_needed(clinic_key, by: admin, due_on: Date.new(2026, 12, 20))
      ask_if_needed(council_key, by: admin, email: "it@council.example")
    end

    it "is only for people who can change the dashboard" do
      post path, params: params
      expect_error(403)

      { jo => 404, analyst => 403, manager => 202 }.each do |user, status|
        sign_in(user)
        post path, params: params
        expect(response.status).to eq(status)
      end
    end

    it "turns off the ones that nobody's answered about, and says how many" do
      sign_in(admin)
      expect_enqueued_with(
        job: Jobs::DiscourseApim::RetireKeys,
        args: {
          user_id: admin.id,
          key_ids: [clinic_key.id],
        },
      ) { post path, params: params }

      expect(response.status).to eq(202)
      expect(response.parsed_body).to eq("keys" => 1)
    end

    it "says what's wrong if it can't" do
      sign_in(admin)
      post path
      expect_error(422, "Key ids can't be blank")

      post path, params: { key_ids: council_key.id }
      expect_error(422, "All of these customers have answered since you opened this page.")

      freeze_time 3.hours.from_now
      post path, params: params
      expect_error(422, "We can't tell which keys are being used at the moment.")
    end
  end
end
