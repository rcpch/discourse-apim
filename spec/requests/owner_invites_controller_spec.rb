# frozen_string_literal: true

require_relative "../support/fake_azure"

RSpec.describe DiscourseApim::OwnerInvitesController do
  let(:azure) { FakeAzure.new }
  let(:clinic_key) { key("free-clinic") }
  let(:path) { "/apim/dashboard/keys/#{clinic_key.id}/invite.json" }
  let(:params) { { email: "jo@clinic.example", message: "This is for your key" } }

  fab!(:admin)
  fab!(:analyst, :user)
  fab!(:outsider, :user)
  fab!(:team) { Fabricate(:group, users: [analyst]) }

  before do
    set_up_apim
    SiteSetting.discourse_apim_dashboard_groups = team.id.to_s
    azure.add_account("clinic", email: "it@clinic.example")
    sync
  end

  def expect_error(status, text = nil)
    expect(response.status).to eq(status)
    expect(response.parsed_body["errors"].join).to include(text) if text
  end

  describe "#create" do
    it "is only for people who can change the dashboard" do
      { outsider => 404, analyst => 403 }.each do |user, status|
        sign_in(user)
        post path, params: params
        expect_error(status)
      end

      expect(Invite.count).to eq(0)
    end

    it "sends an invitation, and says who the key is waiting for" do
      sign_in(admin)
      post path, params: params

      expect(response.status).to eq(201)
      expect(response.parsed_body).to include(
        "id" => clinic_key.id,
        "owner" => nil,
        "invited" => include("email" => "jo@clinic.example"),
      )
      expect(Invite.sole).to have_attributes(
        email: "jo@clinic.example",
        custom_message: "This is for your key",
      )
    end

    it "says what's wrong if it can't" do
      sign_in(admin)
      post path, params: { email: "nonsense" }
      expect_error(422, "Email")

      post path, params: { email: outsider.email }
      expect_error(422, "They already have an account here, as #{outsider.username}")

      post "/apim/dashboard/keys/0/invite.json", params: params
      expect_error(404)

      clinic_key.update!(user: outsider)
      post path, params: params
      expect_error(422, "This key already has an owner.")
    end

    it "stops when Discourse won't let them send any more" do
      RateLimiter.enable
      SiteSetting.max_invites_per_day = 1
      SiteSetting.invite_allowed_groups = team.id.to_s
      SiteSetting.discourse_apim_manager_groups = team.id.to_s
      azure.add_account("ward", email: "it@ward.example")
      sync
      sign_in(analyst)
      post path, params: params
      expect(response.status).to eq(201)

      post "/apim/dashboard/keys/#{key("free-ward").id}/invite.json",
           params: {
             email: "sam@ward.example",
           }
      expect_error(429)
      expect(key("free-ward").invited_email).to be_nil
    end
  end

  describe "#bulk_create" do
    let(:ward_key) { key("free-ward") }
    let(:path) { "/apim/dashboard/invites.json" }
    let(:params) { { key_ids: "#{clinic_key.id},#{ward_key.id}", message: "This is for your key" } }

    before do
      azure.add_account("ward", email: "it@ward.example")
      sync
    end

    it "is only for admins, even if other people can invite customers one at a time" do
      SiteSetting.discourse_apim_manager_groups = team.id.to_s
      SiteSetting.invite_allowed_groups = team.id.to_s

      { outsider => 404, analyst => 403 }.each do |user, status|
        sign_in(user)
        post path, params: params
        expect_error(status)
      end

      expect(Invite.count).to eq(0)
    end

    it "sends the invitations, and says who each key is waiting for" do
      sign_in(admin)
      expect_enqueued_with(job: :process_bulk_invite_emails) { post path, params: params }

      expect(response.status).to eq(201)
      expect(response.parsed_body["keys"]).to contain_exactly(
        include("id" => clinic_key.id, "invited" => include("email" => "it@clinic.example")),
        include("id" => ward_key.id, "invited" => include("email" => "it@ward.example")),
      )
      expect(Invite.pluck(:custom_message).uniq).to eq(["This is for your key"])
    end

    it "says what's wrong if it can't" do
      sign_in(admin)
      post path, params: { message: "This is for your key" }
      expect_error(422)

      screened = ScreenedEmail.block("it@ward.example")
      post path, params: params
      expect_error(422, "We can't invite it@ward.example, so nothing has been sent.")
      expect(Invite.count).to eq(0)

      screened.destroy!
      2.times { post path, params: params }
      expect_error(422, "These customers have all joined or been invited")
    end
  end

  describe "#destroy" do
    it "is only for people who can change the dashboard" do
      sign_in(admin)
      post path, params: params

      { outsider => 404, analyst => 403 }.each do |user, status|
        sign_in(user)
        delete path
        expect_error(status)
      end

      expect(clinic_key.reload.invited_email).to eq("jo@clinic.example")
    end

    it "cancels the invitation" do
      sign_in(admin)
      delete path
      expect_error(404)

      post path, params: params
      delete path
      expect(response.status).to eq(200)
      expect(response.parsed_body).to include("invited" => nil)
      expect(Invite.count).to eq(0)
    end
  end
end
