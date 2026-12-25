# frozen_string_literal: true

require_relative "../support/fake_azure"

RSpec.describe DiscourseApim::MessagesController do
  fab!(:admin) { Fabricate(:admin, email: "sam@team.example") }
  # Can send messages, but not to lots of customers at once
  fab!(:analyst) { Fabricate(:user, email: "alex@team.example", refresh_auto_groups: true) }
  fab!(:team) { Fabricate(:group, users: [analyst]) }
  fab!(:jo) { Fabricate(:user, name: "Jo Lee", email: "jo@clinic.example") }

  let(:azure) { FakeAzure.new }
  let(:clinic_keys) { [key("free-clinic"), key("free-clinic-test")] }
  let(:ward_key) { key("free-ward") }
  let(:key_ids) { DiscourseApim::Key.ids.join(",") }

  before do
    set_up_apim
    SiteSetting.discourse_apim_dashboard_groups = team.id.to_s
    azure.add_account("clinic", email: jo.email)
    azure.add_account("clinic-test", email: jo.email)
    azure.add_account("ward", email: "it@ward.example")
    azure.add_account("council", email: "chris@team.example")
    sync
    key("free-council").update!(display_name: "Westford Council")
  end

  describe "#new" do
    let(:path) { "/apim/dashboard/messages/new.json" }
    let(:params) { { key_ids: } }

    it "is only for people who can see the dashboard" do
      get path, params: params
      expect(response.status).to eq(403)

      sign_in(jo)
      get path, params: params
      expect(response.status).to eq(404)
    end

    it "says who can be messaged, who to email and who there's no address for" do
      sign_in(admin)
      get path, params: params

      expect(response.status).to eq(200)
      expect(response.parsed_body).to match(
        "addressees" => [
          {
            "name" => jo.username,
            "customer" => "Jo Lee",
            "key_ids" => match_array(clinic_keys.map(&:id)),
            "plans" => ["Free"],
          },
        ],
        "emails" => ["it@ward.example"],
        "unreachable" => ["Westford Council"],
      )
    end

    it "gives people who can't message customers everyone's address instead" do
      sign_in(analyst)
      get path, params: params

      expect(response.status).to eq(200)
      expect(response.parsed_body).to eq(
        "addressees" => [],
        "emails" => %w[it@ward.example jo@clinic.example],
        "unreachable" => ["Westford Council"],
      )
    end
  end

  describe "#create" do
    let(:path) { "/apim/dashboard/messages.json" }
    let(:params) do
      { key_ids:, title: "Planned maintenance", message: "Our API will be off on Sunday morning." }
    end

    def expect_problem(text)
      expect(response.status).to eq(422)
      # Without this, the page puts "An error occurred" in front
      expect(response.parsed_body).to eq("errors" => [text], "skip_error_prefix" => true)
    end

    it "is only for people who can message customers" do
      post path, params: params
      expect(response.status).to eq(403)

      { jo => 404, analyst => 403 }.each do |user, status|
        sign_in(user)
        post path, params: params
        expect(response.status).to eq(status)
      end

      expect(Jobs::DiscourseApim::MessageCustomer.jobs).to be_empty
    end

    it "sends the messages, and says how many" do
      sign_in(admin)
      expect_enqueued_with(
        job: Jobs::DiscourseApim::MessageCustomer,
        args: params.slice(:title, :message),
      ) { post path, params: params }

      expect(response.status).to eq(201)
      expect(response.parsed_body).to eq("sent" => 1)
    end

    it "says what's wrong if it can't" do
      sign_in(admin)
      post path, params: { **params, title: "" }
      expect_problem("Title can't be blank")

      post path, params: { **params, key_ids: ward_key.id }
      expect_problem("None of these customers can be messaged here any more.")

      post path, params: { **params, title: "a" * 256 }
      expect_problem("Title is too long (maximum is 255 characters)")
    end
  end
end
