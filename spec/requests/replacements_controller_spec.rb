# frozen_string_literal: true

require_relative "../support/fake_azure"

RSpec.describe DiscourseApim::ReplacementsController do
  fab!(:admin) { Fabricate(:admin, email: "sam@team.example") }
  # Can replace one key, but not message lots of customers
  fab!(:manager) { Fabricate(:user, email: "alex@team.example") }
  fab!(:managers) { Fabricate(:group, users: [manager]) }
  fab!(:jo) { Fabricate(:user, email: "jo@clinic.example") }

  let(:azure) { FakeAzure.new }
  let(:clinic_key) { key("free-clinic") }

  before do
    freeze_time Time.utc(2026, 12, 28, 14, 30)
    set_up_apim
    SiteSetting.discourse_apim_dashboard_groups = managers.id.to_s
    SiteSetting.discourse_apim_manager_groups = managers.id.to_s
    %w[clinic school].each do |name|
      email = name == "clinic" ? jo.email : "it@school.example"
      azure.add_account(name, email:, created: "2025-03-01T09:00:00Z")
    end
    azure.record("free-school", 1.hour.ago, success: 5)
    sync
    DiscourseApim::Sync.stubs(:known_from).returns(Time.utc(2025, 6, 1))
  end

  def expect_error(status, text = nil)
    expect(response.status).to eq(status)
    expect(response.parsed_body["errors"].join).to include(text) if text
  end

  def expect_only_for_admins
    { nil => 403, jo => 404, manager => 403 }.each do |user, status|
      sign_in(user) if user
      yield
      expect_error(status)
    end
  end

  describe "#ask" do
    let(:path) { "/apim/dashboard/replacement-requests.json" }
    let(:params) { { key_ids: clinic_key.id, due_on: "2027-01-22", reason: "It's old." } }

    it "is only for people who can message customers" do
      expect_only_for_admins { post path, params: params }
      expect(DiscourseApim::OwnerNotice.count).to eq(0)
    end

    it "asks, and says how each key is now" do
      sign_in(admin)
      post path, params: { **params, new_spare: true }

      expect(response.status).to eq(201)
      expect(response.parsed_body["keys"].sole).to include(
        "id" => clinic_key.id,
        "can_ask_to_replace" => false,
        "notice" =>
          include("kind" => "replacement_due", "due_on" => "2027-01-22", "new_spare" => true),
      )
    end

    it "says what's wrong if it can't" do
      sign_in(admin)
      post path, params: { **params, reason: "" }
      expect_error(422, "Reason can't be blank")

      post path, params: { **params, key_ids: key("free-school").id }
      expect_error(422, "These keys have been turned off or are already being replaced")
    end
  end

  describe "#replace_unused" do
    let(:path) { "/apim/dashboard/replacements.json" }
    let(:params) { { key_ids: clinic_key.id, reason: "It might not be safe." } }

    it "is only for people who can message customers" do
      expect_only_for_admins { post path, params: params }
      expect(Jobs::DiscourseApim::ReplaceKeys.jobs).to be_empty
    end

    it "says how many are being replaced" do
      sign_in(admin)
      post path, params: params

      expect(response.status).to eq(202)
      expect(response.parsed_body).to eq("keys" => 1)
    end

    it "says what's wrong if it can't" do
      sign_in(admin)
      post path, params: { **params, key_ids: key("free-school").id }
      expect_error(422, "Somebody has used or replaced these keys")

      freeze_time 3.hours.from_now
      post path, params: params
      expect_error(422, "We can't tell which keys are being used")
    end
  end
end
