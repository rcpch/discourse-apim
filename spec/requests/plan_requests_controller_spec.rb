# frozen_string_literal: true

require_relative "../support/fake_azure"

RSpec.describe DiscourseApim::PlanRequestsController do
  let(:azure) { FakeAzure.new }
  let(:clinic_key) { key("free-clinic") }
  let(:path) { "/apim/keys/#{clinic_key.id}/plan-request.json" }
  let(:params) { { plan_id: "paid", reason: "We're opening two more clinics" } }

  fab!(:ann, :user)
  fab!(:outsider, :user)

  before do
    set_up_apim
    azure.add_account("clinic", email: ann.email)
    sync
    clinic_key.update!(user: ann)
    DiscourseApim::Plan.where(azure_id: "paid").update_all(requestable: true)
  end

  def expect_error(status, text = nil)
    expect(response.status).to eq(status)
    expect(response.parsed_body["errors"].join).to include(text) if text
  end

  describe "#create" do
    it "is only for whoever can change the key" do
      post path, params: params
      expect_error(403)

      sign_in(outsider)
      post path, params: params
      expect_error(404)
      post "/apim/keys/0/plan-request.json", params: params
      expect_error(404)

      expect(clinic_key.reload.plan_request).to be_nil
    end

    it "asks for the plan" do
      sign_in(ann)
      post path, params: params

      expect(response.status).to eq(201)
      expect(clinic_key.reload.plan_request).to have_attributes(
        created_by: ann,
        plan: "Paid",
        reason: "We're opening two more clinics",
      )
    end

    it "says what's wrong if it can't" do
      sign_in(ann)
      post path, params: { plan_id: "paid" }
      expect_error(422, "Reason can't be blank")

      post path, params: { plan_id: "free", reason: "We'd like another" }
      expect_error(422, "That plan isn't on offer for this key any more.")

      ask_for_plan(clinic_key, by: ann)
      post path, params: params
      expect_error(422, "Someone has already asked for a different plan for this key.")

      clinic_key.update!(state: "suspended")
      post path, params: params
      expect_error(403)
    end

    it "stops anyone asking over and over" do
      RateLimiter.enable
      sign_in(ann)
      10.times { post path, params: { plan_id: "paid" } }
      expect_error(422)

      post path, params: params
      expect_error(429)
    end
  end

  describe "#destroy" do
    before { ask_for_plan(clinic_key, by: ann) }

    it "is only for whoever can change the key" do
      delete path
      expect_error(403)

      sign_in(outsider)
      delete path
      expect_error(404)

      expect(clinic_key.reload.plan_request).to be_present
    end

    it "withdraws the request" do
      sign_in(ann)
      delete path

      expect(response.status).to eq(200)
      expect(clinic_key.reload.plan_request).to be_nil
    end

    it "says so if it's just been answered" do
      clinic_key.reload.plan_request.perform(Fabricate(:admin), :approve_apim_plan)
      sign_in(ann)
      delete path

      expect_error(422, "This request has just been answered.")
    end
  end
end
