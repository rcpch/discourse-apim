# frozen_string_literal: true

require_relative "../support/fake_azure"

RSpec.describe DiscourseApim::ReferenceController do
  fab!(:jane) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:admin)

  let(:azure) { FakeAzure.new }

  before do
    set_up_apim
    azure.add_api("internal", path: "internal")
    azure.add_endpoint(
      "growth",
      "post",
      "/calculate",
      id: "calculate",
      summary: "Work it out",
      requestBody: {
        content: {
          "application/json" => {
            schema: {
              type: "object",
              required: ["height"],
              properties: {
                height: {
                  type: "number",
                },
              },
            },
          },
        },
      },
    )
    azure.add_endpoint("growth", "get", "/versions", id: "versions")
    azure.add_endpoint("internal", "get", "/secrets", id: "secrets")
    DiscourseApim::Sync.new.catalogue
    sync
  end

  def fetch(**params)
    get "/apim/apis.json", params: params
    response.parsed_body
  end

  def names
    fetch["apis"]&.pluck("id")
  end

  def set(**params)
    put "/apim/apis.json", params: params
    response.parsed_body
  end

  describe "who can read about what" do
    it "shows members the APIs in plans on offer" do
      sign_in(jane)

      expect(names).to eq(["growth"])
      fetch(api: "internal")
      expect(response.status).to eq(404)
      fetch(api: "internal", endpoint: "secrets")
      expect(response.status).to eq(404)
      get "/apim/openapi.json", params: { api: "internal" }
      expect(response.status).to eq(404)
    end

    it "shows people the APIs they have a working key for" do
      azure.add_account("jane", email: jane.email, product: "direct", scope: "/apis/internal")
      sync
      sign_in(jane)
      expect(names).to eq(%w[growth internal])

      SiteSetting.discourse_apim_reference_groups = "1"
      expect(names).to eq(["internal"])

      key("direct-jane").update!(state: "suspended")
      expect(names).to eq([])
      get "/apim/reference"
      expect(response.status).to eq(404)
    end

    it "is only for people who are logged in, unless you choose otherwise" do
      expect(names).to eq([])

      groups = Group::AUTO_GROUPS.values_at(:everyone, :anonymous_users).join("|")
      SiteSetting.discourse_apim_reference_groups = groups
      expect(names).to eq(["growth"])
      expect(fetch(api: "growth")).to include("keys" => [])
      expect(fetch(api: "growth", endpoint: "calculate")).to include("keys" => [])
      get "/apim/reference/growth/calculate"
      expect(response.status).to eq(200)

      SiteSetting.login_required = true
      expect(names).to be_nil
    end

    it "lets admins choose which are listed" do
      sign_in(admin)
      expect(fetch["apis"].map { |api| api.slice("id", "restricted") }).to eq(
        [{ "id" => "growth", "restricted" => false }, { "id" => "internal", "restricted" => true }],
      )
      set(api: "internal", listed: true)
      expect(set(api: "growth", listed: false)["settings"]).to include(
        "listed" => false,
        "on_offer" => true,
      )
      sign_in(jane)
      expect(names).to eq(["internal"])

      sign_in(admin)
      %w[internal growth].each { |id| set(api: id, listed: "") }
      sign_in(jane)
      expect(names).to eq(["growth"])
    end

    it "keeps changes to admins" do
      sign_in(jane)
      set(api: "growth", listed: false)
      set(api: "growth", endpoint: "calculate", try_it: true)

      expect(response.status).to eq(403)
      expect(DiscourseApim::Api.where(listed: false)).to be_empty
      expect(DiscourseApim::Operation.where(try_it: true)).to be_empty
    end
  end

  describe "an API" do
    before { sign_in(jane) }

    it "starts with an endpoint that should work, or the one an admin chose" do
      expect(fetch(api: "growth")).to include(
        "base_url" => "https://example.azure-api.net/growth/v1",
        "sign_up_path" => "/u/#{jane.username}/apim",
        "first" => a_hash_including("id" => "versions"),
      )

      sign_in(admin)
      set(api: "growth", first_endpoint: "calculate")
      sign_in(jane)
      expect(fetch(api: "growth")["first"]).to include(
        "id" => "calculate",
        "made_up" => true,
        "example" => {
          "parameters" => {
          },
          "body" => {
            "height" => 1,
          },
        },
      )
    end

    it "can be downloaded for other tools, with the address people should use" do
      SiteSetting.discourse_apim_gateway_url = "https://api.example.com"
      DiscourseApim::Sync.new.catalogue
      get "/apim/openapi.json", params: { api: "growth" }

      expect(response.parsed_body["servers"]).to eq(
        [{ "url" => "https://api.example.com/growth/v1" }],
      )
      expect(response.parsed_body["paths"].keys).to eq(%w[/calculate /versions])
    end
  end

  describe "an endpoint" do
    it "uses an example that an admin has given" do
      sign_in(admin)
      example = { parameters: { a: "1" }, body: { height: 80 }, other: 1 }
      result = set(api: "growth", endpoint: "calculate", example: example.to_json)

      expect(result).to include(
        "example" => {
          "parameters" => {
            "a" => "1",
          },
          "body" => {
            "height" => 80,
          },
        },
        "made_up" => false,
        "customised" => true,
        "try_it" => false,
      )
      expect(UserHistory.where(custom_type: "apim_reference_changed").last.details).to include(
        "endpoint: POST /calculate",
      )

      expect(set(api: "growth", endpoint: "calculate", example: "")["example"]["body"]).to eq(
        "height" => 1,
      )
      set(api: "growth", endpoint: "calculate", example: "{")
      expect(response.status).to eq(400)
    end

    it "lists the discussions about it that people can see" do
      SearchIndexer.enable
      talk = ->(raw, **options) do
        SearchIndexer.index(Fabricate(:post, raw: raw, **options), force: true)
        Post.last.topic
      end
      private_category = Fabricate(:private_category, group: Group[:admins])

      about = talk.call("Why does POST /calculate want a height in centimetres?")
      talk.call("How do people calculate things?")
      secret =
        talk.call(
          "We know /calculate is slow",
          topic: Fabricate(:topic, category: private_category),
        )

      sign_in(jane)
      result = fetch(api: "growth", endpoint: "calculate")
      expect(result["topics"].pluck("title")).to eq([about.title])
      expect(result["search_path"]).to eq("/search?q=%22%2Fcalculate%22")

      sign_in(admin)
      expect(fetch(api: "growth", endpoint: "calculate")["topics"].pluck("title")).to include(
        secret.title,
      )
    end
  end
end
