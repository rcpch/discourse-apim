# frozen_string_literal: true

require_relative "../support/fake_azure"

RSpec.describe DiscourseApim::McpTools do
  fab!(:jane) { Fabricate(:user, email: "jane@example.org", refresh_auto_groups: true) }
  fab!(:analyst, :user)
  fab!(:team) { Fabricate(:group, users: [analyst]) }

  let(:azure) { FakeAzure.new }
  let(:keys_scope) { described_class::KEYS_SCOPE }
  let(:customers_scope) { described_class::CUSTOMERS_SCOPE }

  before do
    SiteSetting.mcp_server_enabled = true
    set_up_apim
    SiteSetting.discourse_apim_dashboard_groups = team.id.to_s
    azure.add_endpoint(
      "growth",
      "post",
      "/calculate",
      id: "calculate",
      description: "## Before you start\n- Use *centimetres*",
      parameters: [{ name: "units", in: "query", description: "Such as `cm`" }],
    )
    azure.add_api("internal", path: "internal")
    azure.add_account("jane", email: jane.email)
    azure.add_account("clinic", email: "someone@clinic.example")
    DiscourseApim::Sync.new.catalogue
    sync
    described_class::TOOLS.each do |tool|
      McpPrimitive.create!(kind: "tool", identifier: tool::IDENTIFIER, enabled: true)
    end
  end

  # As if they'd agreed to let an assistant do all of this
  def connect(user, *scopes)
    scopes = [DiscourseMcp::INITIAL_SCOPE, *scopes]
    group = Fabricate(:group, users: [user])
    scopes.each { |scope| McpGroupScope.create!(group:, scope:) }
    client =
      McpOauthClient.create!(
        client_id: SecureRandom.hex,
        name: "Assistant",
        registration_type: "pre_registered",
        trust_state: "approved",
        redirect_uris: ["http://127.0.0.1/callback"],
      )
    authorization =
      DiscourseMcp::OAuth::AuthorizationGrant.create!(
        user:,
        client:,
        redirect_uri: client.redirect_uris.first,
        requested_scopes: scopes,
      )
    @token = McpOauthAccessToken.issue!(authorization:)
  end

  def send_request(method, **params)
    post "/mcp",
         params: { jsonrpc: "2.0", id: 1, method:, params: }.to_json,
         headers: {
           "HTTP_AUTHORIZATION" => "Bearer #{@token}",
           "CONTENT_TYPE" => "application/json",
           "HTTP_ACCEPT" => "application/json, text/event-stream",
           "HTTP_MCP_PROTOCOL_VERSION" => DiscourseMcp::LEGACY_PROTOCOL_VERSION,
         }
    response.parsed_body
  end

  def call_tool(tool, **arguments)
    send_request("tools/call", name: tool::IDENTIFIER, arguments:)
  end

  def result_of(tool, **arguments)
    result = call_tool(tool, **arguments).fetch("result")
    expect(result["isError"]).to eq(false), result["content"].inspect

    content = result["structuredContent"]
    schema = JSONSchemer.schema(JSON.parse(tool::OUTPUT_SCHEMA.to_json))
    expect(schema.validate(content).to_a).to be_empty
    content
  end

  def problem_with(tool, **arguments)
    result = call_tool(tool, **arguments).fetch("result")
    result["content"].first["text"] if result["isError"]
  end

  it "only offers people what they've agreed to, once an admin's turned it on" do
    connect(jane, keys_scope)
    names = -> { send_request("tools/list").dig("result", "tools").pluck("name") }
    expect(names.call).to contain_exactly(
      "discourse_apim_list_keys",
      "discourse_apim_get_key_usage",
      "discourse_apim_list_apis",
      "discourse_apim_get_api",
      "discourse_apim_get_endpoint",
    )

    McpPrimitive.where(identifier: "discourse_apim_list_keys").update_all(enabled: false)
    expect(names.call).not_to include("discourse_apim_list_keys")
    SiteSetting.discourse_apim_enabled = false
    expect(names.call).to be_empty
    expect(call_tool(described_class::ListApis)).to include("error")
  end

  it "can't change anything" do
    connect(analyst, keys_scope, customers_scope)
    tools = send_request("tools/list").dig("result", "tools")
    expect(tools.size).to eq(8)
    expect(tools.pluck("annotations")).to all(include("readOnlyHint" => true))
  end

  it "takes out any key that someone's written down, even if the site doesn't look for them" do
    connect(analyst, keys_scope, customers_scope)
    DiscourseApim::Fingerprints.new.update
    add_calls("free-jane", 1, 5)
    secret = azure.secret("free-jane")
    key("free-jane").update!(purpose: "Charts, with #{secret}")

    result = result_of(described_class::ListCustomers)
    expect(result["customers"].sole["purposes"]).to eq(["Charts, with [API key removed]"])
    expect(response.body).not_to include(secret)
  end

  describe "saying where to connect an assistant" do
    let(:address) { "#{Discourse.base_url}/mcp" }

    def address_from(path, **params)
      get path, params: params
      response.parsed_body["assistant_address"]
    end

    def allow(user, scope)
      McpGroupScope.create!(group: Fabricate(:group, users: [user]), scope:)
    end

    it "tells people on their own pages, if it could look up what's there" do
      own_keys = -> { address_from("/apim/keys.json", username: jane.username) }
      sign_in(jane)
      expect(own_keys.call).to be_nil

      allow(jane, keys_scope)
      expect(own_keys.call).to eq(address)
      expect(address_from("/apim/apis.json", api: "growth")).to eq(address)

      McpPrimitive.where(identifier: "discourse_apim_list_keys").update_all(enabled: false)
      expect(own_keys.call).to be_nil
      SiteSetting.mcp_server_enabled = false
      expect(address_from("/apim/apis.json", api: "growth")).to be_nil
    end

    it "doesn't on somebody else's page, as it wouldn't be about their keys" do
      admin = Fabricate(:admin)
      allow(admin, keys_scope)
      sign_in(admin)

      expect(address_from("/apim/keys.json", username: jane.username)).to be_nil
      expect(address_from("/apim/keys.json", username: admin.username)).to eq(address)
    end

    it "tells your team on the dashboard, if it could look up customers" do
      sign_in(analyst)
      allow(analyst, keys_scope)
      expect(address_from("/apim/dashboard.json")).to be_nil

      allow(analyst, customers_scope)
      expect(address_from("/apim/dashboard.json")).to eq(address)
    end

    it "doesn't tell visitors, who'd have to log in" do
      groups = Group::AUTO_GROUPS.values_at(:everyone, :anonymous_users).join("|")
      SiteSetting.discourse_apim_reference_groups = groups
      McpGroupScope.create!(group_id: Group::AUTO_GROUPS[:logged_in_users], scope: keys_scope)

      expect(address_from("/apim/apis.json", api: "growth")).to be_nil
      expect(response.status).to eq(200)
    end
  end

  describe "asking about your own keys" do
    fab!(:clinic) { Fabricate(:group, full_name: "Northshire Clinic", users: [jane]) }

    before { connect(jane, keys_scope) }

    it "has theirs and their groups', with how each is doing" do
      result = result_of(described_class::ListKeys)
      expect(result["url"]).to eq("#{Discourse.base_url}/u/#{jane.username}/apim")
      expect(result["keys"].sole).to include(
        "id" => key("free-jane").id,
        "plan" => "Free",
        "group" => nil,
        "status" => "never_used",
        "last_30_days" => {
          "successful_calls" => 0,
          "rejected_calls" => 0,
          "average_ms" => nil,
        },
        "limit" => a_hash_including("calls" => 250, "remaining" => 250, "blocks_calls" => true),
        "apis" => [{ "id" => "growth", "name" => "Growth API" }],
      )

      key("free-clinic").update!(group: clinic, assigned: true)
      expect(result_of(described_class::ListKeys)["keys"].pluck("group")).to eq(
        [nil, "Northshire Clinic"],
      )
    end

    it "says what they need to know, and do" do
      SiteSetting.discourse_apim_remove_posted_keys = true
      DiscourseApim::Fingerprints.new.update
      Fabricate(:post, user: jane, raw: "Why doesn't #{azure.secret("free-jane")} work?")
      add_api_usage(2..40)
      add_api_usage(1, failed: 60, keys_failed: 3)
      DiscourseApim::OwnerNotice.create!(
        key: key("free-jane"),
        user: analyst,
        kind: "replacement_due",
        reason: "It's in your public code",
        due_on: 3.days.from_now,
      )

      expect(result_of(described_class::ListKeys)["keys"].sole).to include(
        "found_in_post" => a_hash_including("others_could_have_seen_it" => false),
        "api_problems" => [a_hash_including("api" => "Growth API", "kind" => "failing")],
        "notice_from_team" => a_hash_including("reason" => "It's in your public code"),
      )
      expect(response.body).not_to include(azure.secret("free-jane"))
      # They hear from the team, rather than from one of them
      expect(response.body).not_to include(analyst.username)
    end

    it "says if they've been asked whether they still need one" do
      asked = -> { result_of(described_class::ListKeys)["keys"].sole["asked_if_still_needed"] }
      expect(asked.call).to be_nil

      ask_if_needed(key("free-jane"), by: analyst, due_on: 1.day.ago)
      expect(asked.call).to include("state" => "overdue")
      expect(asked.call).not_to have_key("username")
    end

    it "says why calls went wrong, and what to do" do
      add_calls("free-jane", [1, 40], 5)
      add_errors("free-jane", 2, 30, code: 429, reason: "RateLimitExceeded")

      result = result_of(described_class::GetKeyUsage, key_id: key("free-jane").id, days: 7)
      expect(result["days"].size).to eq(7)
      expect(result["days"].sum { |day| day["successful_calls"] }).to eq(5)
      expect(result["problems"].sole).to include(
        "code" => 429,
        "calls" => 30,
        "advice" => I18n.t("discourse_apim.causes.rate.advice"),
      )
      expect(result["problems_known_from"]).to eq("2025-12-01")
      expect(result["years"].sum { |year| year["successful_calls"] }).to eq(10)
    end

    it "doesn't have anyone else's" do
      other = key("free-clinic").id
      expect(problem_with(described_class::GetKeyUsage, key_id: other)).to eq(
        I18n.t("discourse_apim.mcp.key_not_found"),
      )
    end
  end

  describe "asking about the API reference" do
    before { connect(jane, keys_scope) }

    it "has the APIs they can read about, and how to call each endpoint" do
      expect(result_of(described_class::ListApis)["apis"].pluck("id")).to eq(["growth"])

      result = result_of(described_class::GetApi, api_id: "growth")
      expect(result["api"]).to include(
        "base_url" => "https://example.azure-api.net/growth/v1",
        "key_header" => "Subscription-Key",
        "version_header" => nil,
        "url" => "#{Discourse.base_url}/apim/reference/growth",
      )
      expect(result["endpoints"].sole).to include("id" => "calculate", "url_path" => "/calculate")

      result = result_of(described_class::GetEndpoint, api_id: "growth", endpoint_id: "calculate")
      expect(result).to include(
        "description" => "## Before you start\n\n- Use *centimetres*",
        "parameters" => [a_hash_including("name" => "units", "description" => "Such as `cm`")],
        "your_keys" => [a_hash_including("id" => key("free-jane").id)],
        "get_a_key_url" => nil,
      )
    end

    it "says where to get a key, if they don't have one" do
      key("free-jane").update!(user: nil, assigned: true)

      expect(result_of(described_class::GetApi, api_id: "growth")).to include(
        "your_keys" => [],
        "get_a_key_url" => "#{Discourse.base_url}/u/#{jane.username}/apim",
      )
    end

    it "only mentions topics if they've agreed to let it read those" do
      SearchIndexer.enable
      Fabricate(:post, raw: "Which units does /calculate use?", topic: Fabricate(:topic))
      endpoint = { api_id: "growth", endpoint_id: "calculate" }
      expect(result_of(described_class::GetEndpoint, **endpoint)["topics"]).to be_empty

      connect(jane, keys_scope, DiscourseMcp::Scopes::CONTENT_READ)
      expect(result_of(described_class::GetEndpoint, **endpoint)["topics"].size).to eq(1)
    end

    it "doesn't have any they can't read about" do
      expect(problem_with(described_class::GetApi, api_id: "internal")).to eq(
        I18n.t("discourse_apim.mcp.api_not_found"),
      )
      expect(
        problem_with(described_class::GetEndpoint, api_id: "growth", endpoint_id: "missing"),
      ).to eq(I18n.t("discourse_apim.mcp.endpoint_not_found"))
    end
  end

  describe "asking about customers" do
    before do
      add_calls("free-jane", 1, 5)
      add_calls("free-clinic", 1, 200)
      add_errors("free-clinic", 1, 100, code: 401)
      add_blocked("free-jane", 2, 40)
      key("free-jane").update!(organisation: "Northshire", purpose: "Charts for clinics")
    end

    it "is only for people who can see the dashboard" do
      connect(jane, keys_scope, customers_scope)
      [
        described_class::ListCustomers,
        described_class::GetUsageReport,
        described_class::GetApiHealth,
      ].each do |tool|
        call_tool(tool)
        expect(response.status).to eq(403)
      end
    end

    it "needs them to have agreed to it, even to look at a customer's key" do
      id = key("free-clinic").id
      connect(analyst, keys_scope)
      call_tool(described_class::GetKeyUsage, key_id: id)
      expect(response.status).to eq(403)
      expect(response.headers["WWW-Authenticate"]).to include(customers_scope)

      connect(analyst, keys_scope, customers_scope)
      result = result_of(described_class::GetKeyUsage, key_id: id)
      expect(result).to include(
        "url" => "#{Discourse.base_url}/apim?key=#{id}",
        "problems" => [a_hash_including("code" => 401, "calls" => 100)],
      )
      expect(problem_with(described_class::GetKeyUsage, key_id: -1)).to eq(
        I18n.t("discourse_apim.mcp.key_not_found"),
      )
    end

    it "has what each customer uses and what to do about it, but not who to write to" do
      connect(analyst, customers_scope)
      names = ->(**arguments) do
        result_of(described_class::ListCustomers, **arguments)["customers"].pluck("name")
      end

      expect(names.call).to eq(%w[clinic.example Northshire])
      expect(names.call(needs_action: true)).to eq(["Northshire"])
      expect(names.call(search: "charts FOR")).to eq(["Northshire"])

      result = result_of(described_class::ListCustomers, limit: 1, offset: 1)
      expect(result).to include("total_customers" => 2, "next_offset" => nil)
      expect(result["customers"].sole).to include(
        "agreed" => "free",
        "successful_calls_last_12_months" => 5,
        "limit" => a_hash_including("calls" => 250, "blocks_calls" => true),
        "next_steps" => [a_hash_including("reasons" => [a_string_including("40")])],
        "keys" => [
          a_hash_including(
            "id" => key("free-jane").id,
            "customer" => "Northshire",
            "plan" => "Free",
          ),
        ],
      )
      expect(response.body).not_to include(jane.email)
      expect(result_of(described_class::ListCustomers, limit: 1)["next_offset"]).to eq(1)
    end

    it "has each customer's calls in a month or year" do
      connect(analyst, customers_scope)
      month = 1.day.ago.utc.strftime("%Y-%m")
      result = result_of(described_class::GetUsageReport, period: month)
      expect(result["totals"]).to include("calls" => 205, "organisations" => 2)
      expect(result["customers"].first).to include(
        "name" => "clinic.example",
        "successful_calls_by_month" => {
          month => 200,
        },
      )

      expect(problem_with(described_class::GetUsageReport, period: "1999")).to include(
        DiscourseApim::UsagePeriod.years.first.id,
      )
    end

    it "has how each API is doing" do
      add_api_usage(2..40)
      add_api_usage(1, failed: 60, keys_failed: 3)
      connect(analyst, customers_scope)

      result = result_of(described_class::GetApiHealth)
      expect(result["apis"].sole).to include("id" => "growth", "status" => "failing")
      expect(result["problems"].sole).to include("current" => true, "keys_failed" => 3)
    end
  end
end
