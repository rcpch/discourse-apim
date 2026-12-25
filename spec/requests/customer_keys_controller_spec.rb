# frozen_string_literal: true

require_relative "../support/fake_azure"

RSpec.describe DiscourseApim::CustomerKeysController do
  let(:azure) { FakeAzure.new }
  let(:clinic_key) { key("free-clinic") }
  let(:path) { "/apim/dashboard/keys/#{clinic_key.id}" }

  fab!(:admin)
  fab!(:analyst, :user)
  fab!(:manager, :user)
  fab!(:jo) { Fabricate(:user, email: "jo@clinic.example") }
  fab!(:analysts) { Fabricate(:group, users: [analyst]) }
  fab!(:managers) { Fabricate(:group, users: [manager]) }

  before do
    set_up_apim
    SiteSetting.discourse_apim_dashboard_groups = "#{analysts.id}|#{managers.id}"
    SiteSetting.discourse_apim_manager_groups = managers.id.to_s
    azure.add_account("clinic", email: jo.email)
    sync
  end

  def expect_error(status, text = nil)
    expect(response.status).to eq(status)
    expect(response.parsed_body["errors"].join).to include(text) if text
  end

  def expect_only_for_managers
    { nil => 403, jo => 404, analyst => 403, manager => 200 }.each do |user, status|
      sign_in(user) if user
      yield
      expect(response.status).to eq(status)
    end
  end

  describe "#suspend" do
    let(:params) { { reason: "Your contract has ended." } }

    it "is only for people who can change the dashboard" do
      expect_only_for_managers { put "#{path}/suspend.json", params: params }
    end

    it "turns the key off, and says how it is now" do
      sign_in(admin)
      put "#{path}/suspend.json", params: params

      expect(response.parsed_body).to include(
        "id" => clinic_key.id,
        "status" => "suspended",
        "state" => "suspended",
        "notice" =>
          include(
            "kind" => "suspended",
            "reason" => "Your contract has ended.",
            "username" => admin.username,
          ),
      )
    end

    it "says what's wrong if it can't" do
      sign_in(admin)
      put "#{path}/suspend.json"
      expect_error(422, "Reason can't be blank")

      put "/apim/dashboard/keys/0/suspend.json", params: params
      expect_error(404)

      azure.stubs(:change_subscription_state).raises(DiscourseApim::AzureApim::Error.new("Not now"))
      put "#{path}/suspend.json", params: params
      expect_error(502)

      clinic_key.update!(state: "suspended")
      put "#{path}/suspend.json", params: params
      expect_error(422, "This key has already been turned off.")
    end

    it "never looks as if it's worked when it hasn't" do
      DiscourseApim::OwnerNotice.any_instance.stubs(:save).raises(ActiveRecord::StatementInvalid)
      sign_in(admin)
      put "#{path}/suspend.json", params: params

      expect(response.status).to eq(422)
      expect(response.parsed_body).to include("failed" => "FAILED")
    end
  end

  describe "#reactivate" do
    before { clinic_key.update!(state: "suspended") }

    it "is only for people who can change the dashboard" do
      expect_only_for_managers { put "#{path}/reactivate.json" }
    end

    it "turns the key back on, and says how it is now" do
      sign_in(admin)
      put "#{path}/reactivate.json"

      expect(response.parsed_body).to include("state" => "active", "notice" => nil)
    end

    it "says so if somebody else already has" do
      clinic_key.update!(state: "active")
      sign_in(admin)
      put "#{path}/reactivate.json"

      expect_error(422, "This key is already working.")
    end
  end

  describe "#keep" do
    before { ask_if_needed(clinic_key, by: admin) }

    it "is only for people who can change the dashboard" do
      expect_only_for_managers { put "#{path}/keep.json" }
    end

    it "keeps the key, and says how it is now" do
      sign_in(admin)
      put "#{path}/keep.json"

      expect(response.parsed_body).to include(
        "id" => clinic_key.id,
        "state" => "active",
        "idle_check" => include("state" => "kept"),
      )
    end

    it "says so if they've already answered, or weren't asked" do
      clinic_key.idle_check.resolve("kept")
      sign_in(admin)
      put "#{path}/keep.json"
      expect_error(422, "Somebody has already answered this, or used the key since we asked.")

      clinic_key.idle_check.destroy!
      put "#{path}/keep.json"
      expect_error(404)
    end
  end

  describe "#retire" do
    let(:idle_check) { ask_if_needed(clinic_key, by: admin) }

    before { idle_check }

    it "is only for people who can change the dashboard" do
      expect_only_for_managers { put "#{path}/retire.json" }
    end

    it "turns the key off, and says how it is now" do
      sign_in(admin)
      put "#{path}/retire.json"

      expect(response.parsed_body).to include(
        "id" => clinic_key.id,
        "state" => "suspended",
        "idle_check" => include("state" => "turned_off"),
        "notice" => include("reason" => include("we were told that it isn't needed any more")),
      )
    end

    it "says why it can't if they haven't answered, but still could" do
      sign_in(admin)
      put "#{path}/retire.json", params: { unanswered: true }
      expect_error(422, "Somebody has already answered this, or used the key since we asked.")

      idle_check.update!(due_on: 1.day.ago)
      put "#{path}/retire.json", params: { unanswered: true }
      expect_error(422, "We can't tell which keys are being used at the moment.")
    end
  end

  describe "#replace" do
    let(:params) { { reason: "It was on a public website." } }

    it "is only for people who can change the dashboard" do
      expect_only_for_managers { put "#{path}/replace.json", params: params }
    end

    it "replaces the key, without saying what the new one is" do
      sign_in(admin)
      put "#{path}/replace.json", params: params

      expect(response.parsed_body).to include("notice" => include("kind" => "replaced"))
      expect(response.body).not_to include(azure.secret("free-clinic", "secondary"))
    end

    it "says so if it's been turned off" do
      clinic_key.update!(state: "suspended")
      sign_in(admin)
      put "#{path}/replace.json", params: params

      expect_error(422, "This key has already been turned off.")
    end
  end

  describe "#ask_for_replacement" do
    let(:params) { { reason: "It's an old one", due_on: 1.week.from_now.to_date.iso8601 } }

    it "is only for people who can change the dashboard" do
      expect_only_for_managers { post "#{path}/replacement-request.json", params: params }
    end

    it "asks for it to be replaced, and says when by" do
      sign_in(admin)
      post "#{path}/replacement-request.json", params: params

      expect(response.parsed_body["notice"]).to include(
        "kind" => "replacement_due",
        "due_on" => params[:due_on],
        "overdue" => false,
      )
    end

    it "says what's wrong if it can't" do
      sign_in(admin)
      post "#{path}/replacement-request.json", params: { **params, due_on: Date.current.iso8601 }
      expect_error(422, "Due on must be greater than")

      clinic_key.update!(user: nil)
      post "#{path}/replacement-request.json", params: params
      expect_error(422, "Nobody has this key here any more, so there's nobody to ask.")
    end
  end

  describe "#stop_asking_for_replacement" do
    before do
      clinic_key.notices.replacement_due.create!(
        reason: "It's an old one",
        due_on: 1.week.from_now,
        user: admin,
      )
    end

    it "is only for people who can change the dashboard" do
      expect_only_for_managers { delete "#{path}/replacement-request.json" }
    end

    it "withdraws the request" do
      sign_in(admin)
      delete "#{path}/replacement-request.json"

      expect(response.parsed_body).to include("id" => clinic_key.id, "notice" => nil)
    end

    it "says so if they've just replaced it" do
      clinic_key.finish_replacing
      sign_in(admin)
      delete "#{path}/replacement-request.json"

      expect_error(422, "This key has been replaced, or somebody else has withdrawn the request.")
    end
  end
end
