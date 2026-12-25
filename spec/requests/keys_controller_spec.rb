# frozen_string_literal: true

require_relative "../support/fake_azure"

RSpec.describe DiscourseApim::KeysController do
  let(:azure) { FakeAzure.new }

  fab!(:jane) { Fabricate(:user, email: "jane.smith@example.com") }
  fab!(:lookalike) { Fabricate(:user, email: "jane7smith@example.com") }
  fab!(:admin)

  let(:old_id) { "jane-smith-example-com" }

  before do
    set_up_apim
    SiteSetting.discourse_apim_confirm_before_showing_keys = false
  end

  def store_id(owner, id)
    owner.custom_fields["apim"] = { "username" => id }
    owner.save_custom_fields
  end

  def page(params)
    get "/apim/keys.json", params: params
    response.parsed_body
  end

  def references(user)
    sign_in(user)
    page(username: user.username)["keys"].map { |key| key["reference"] }
  end

  def sign_up(user, plan: "free", **details)
    sign_in(user)
    post "/apim/keys.json",
         params: {
           username: user.username,
           plan_id: plan,
           organisation: "Northshire Hospital",
           purpose: "Charts in our patient record",
           **details,
         }
  end

  describe "#index" do
    it "asks logged out visitors to log in" do
      get "/apim/keys.json", params: { username: jane.username }

      expect(response.status).to eq(403)
    end

    it "does nothing until Azure is set up" do
      SiteSetting.discourse_apim_azure_service_name = ""
      sign_in(jane)

      expect(page(username: jane.username)["keys"]).to be_nil
      expect(response.status).to eq(404)
    end

    it "shows which endpoints a key is used for" do
      azure.add_endpoint("growth", "post", "/calculate", id: "calculate")
      azure.add_account(old_id, email: jane.email)
      azure.record("free-#{old_id}", 2.days.ago, operation: "calculate", success: 5, other: 1)
      azure.record("free-#{old_id}", 1.hour.ago, operation: "calculate", success: 2)
      azure.record("free-#{old_id}", 1.hour.ago, other: 3)
      azure.record("free-#{old_id}", 60.days.ago, operation: "calculate", success: 100)
      sync
      sign_in(jane)

      used = [
        {
          "calls" => 8,
          "api" => "Growth API",
          "endpoint" => "POST /calculate",
          "path" => "/apim/reference/growth/calculate",
        },
        {
          "calls" => 3,
          "api" => "Growth API",
          "endpoint" => nil,
          "path" => "/apim/reference/growth",
        },
      ]
      expect(page(username: jane.username)["keys"].sole["endpoints"]).to eq(used)

      get "/apim/keys/#{key("free-#{old_id}").id}.json", params: { days: 90 }
      expect(response.parsed_body["endpoints"].first).to include("calls" => 108)
    end

    it "shows calls by month and year" do
      freeze_time Time.utc(2026, 11, 24, 14, 30)
      azure.add_account(old_id, email: jane.email)
      azure.record("free-#{old_id}", Time.utc(2025, 12, 3), success: 5, other: 1)
      azure.record("free-#{old_id}", Time.utc(2026, 11, 2), success: 2)
      sync
      sign_in(jane)

      years = [
        {
          "name" => "2026 so far",
          "starts_on" => "2026-01-01",
          "calls" => 2,
          "months" => [*[0] * 10, 2, nil],
        },
        {
          "name" => "2025",
          "starts_on" => "2025-01-01",
          "calls" => 5,
          "months" => [*[nil] * 11, 5],
        },
      ]
      expect(page(username: jane.username)["keys"].sole["years"]).to eq(years)

      get "/apim/keys/#{key("free-#{old_id}").id}.json", params: { days: 30 }
      expect(response.parsed_body["years"]).to eq(years)
    end

    context "when matching people to keys" do
      it "shows people the keys they already have, including ones that aren't on a plan" do
        azure.add_account(old_id, email: "Jane.Smith@example.com")
        azure.add_account(
          old_id,
          email: "Jane.Smith@example.com",
          product: "direct",
          scope: "/apis/growth",
        )
        sync

        expect(references(jane)).to contain_exactly("free-#{old_id}", "direct-#{old_id}")
      end

      it "never gives someone's keys to a person with a similar email" do
        azure.add_account(old_id, email: jane.email)
        store_id(jane, old_id)
        store_id(lookalike, old_id)
        sync

        expect(references(lookalike)).to be_empty
        post "/apim/keys/#{key("free-#{old_id}").id}/reveal.json"
        expect(response.status).to eq(404)
        expect(references(jane)).to eq(["free-#{old_id}"])
      end

      it "gives people with similar emails separate Azure users" do
        azure.add_account(old_id, email: jane.email)
        store_id(lookalike, old_id)
        sync

        sign_up(lookalike)

        expect(response.status).to eq(201)
        expect(references(lookalike)).to match([/\Afree-discourse-user-#{lookalike.id}-\h{8}\z/])
        expect(azure.find_user(user: old_id).dig("properties", "email")).to eq(jane.email)
      end

      it "keeps someone's keys when they change email, even if the old address is reused" do
        azure.add_account(old_id, email: jane.email)
        sync

        jane.update!(email: "jane@example.org")
        newcomer = Fabricate(:user, email: "jane.smith@example.com")
        2.times { sync }

        expect(references(newcomer)).to be_empty
        expect(references(jane)).to eq(["free-#{old_id}"])
        expect(DiscourseApim::AzureUserId.find(newcomer)).to be_nil
      end

      it "doesn't match an address that hasn't been verified" do
        azure.add_account(old_id, email: jane.email)
        jane.update!(active: false)
        sync

        expect(key("free-#{old_id}").user_id).to be_nil
      end

      it "gives people who come back with a new account their Azure user back" do
        sync
        sign_up(lookalike)
        original = references(lookalike)
        email = lookalike.email
        UserDestroyer.new(admin).destroy(lookalike)
        sync
        returner = Fabricate(:user, email: email)
        sync

        expect(references(returner)).to eq(original)
        expect(azure.users.size).to eq(1)
      end

      it "keeps groups with similar names apart" do
        team1 = Fabricate(:group, name: "team1")
        team2 = Fabricate(:group, name: "team2")
        azure.add_account(
          "team-",
          email: "p@example.com",
          first_name: "team1",
          last_name: "discourse group",
        )
        [team1, team2].each { |team| store_id(team, "team-") }
        sync

        expect(key("free-team-").group).to eq(team1)
      end

      it "keeps using the Azure user an admin once chose for a group" do
        team = Fabricate(:group, name: "team2")
        azure.add_account("made-by-hand", email: "customer@example.org")
        store_id(team, "made-by-hand")
        sync

        expect(key("free-made-by-hand").group).to eq(team)
      end
    end

    context "when somebody else opens a page" do
      fab!(:group)
      fab!(:member) { Fabricate(:user).tap { |user| group.add(user) } }

      before do
        azure.add_account(old_id, email: jane.email)
        azure.add_account("customer", email: "customer@example.org")
        sync
        key("free-customer").update!(group_id: group.id, assigned: true)
      end

      it "is only the person themselves and admins" do
        sign_in(lookalike)
        page(username: jane.username)
        expect(response.status).to eq(404)

        sign_in(admin)
        row = page(username: jane.username)["keys"].sole
        expect(row["can_reveal"]).to eq(false)
        post "/apim/keys/#{row["id"]}/reveal.json"
        expect(response.status).to eq(404)
      end

      it "is only members and admins for a group" do
        sign_in(jane)
        page(group_name: group.name)
        expect(response.status).to eq(404)

        [member, admin].each do |user|
          sign_in(user)
          expect(page(group_name: group.name)["keys"].sole["can_reveal"]).to eq(true)
          post "/apim/keys/#{key("free-customer").id}/reveal.json"
          expect(response.parsed_body["current"]).to eq(azure.secret("free-customer"))
        end
      end

      it "only links to it from a group's page for people it's useful to" do
        show_tab = ->(user, group) do
          sign_in(user)
          get "/g/#{group.name}.json"
          response.parsed_body["group"]["show_apim_keys"]
        end
        other = Fabricate(:group).tap { |g| g.add(member) }

        expect(show_tab.call(member, group)).to eq(true)
        expect(show_tab.call(member, other)).to eq(false)
        expect(show_tab.call(jane, group)).to eq(false)
        expect(show_tab.call(admin, other)).to eq(true)
        expect(show_tab.call(admin, Group[:trust_level_0])).to eq(false)
      end

      it "offers a message to the team, if they're allowed to send one" do
        team = Fabricate(:group, messageable_level: Group::ALIAS_LEVELS[:everyone])
        member.update!(trust_level: TrustLevel[0])
        sign_in(member)
        expect(page(group_name: group.name)["help_group"]).to be_nil

        SiteSetting.discourse_apim_team_group = team.id
        expect(page(group_name: group.name)["help_group"]).to eq(team.name)

        team.update!(messageable_level: Group::ALIAS_LEVELS[:members_mods_and_admins])
        expect(page(group_name: group.name)["help_group"]).to be_nil

        # They'd be asking themselves
        sign_in(admin)
        expect(page(group_name: group.name)["help_group"]).to be_nil
      end

      it "is never for one of Discourse's automatic groups" do
        sign_in(admin)
        page(group_name: "trust_level_0")
        expect(response.status).to eq(404)
      end

      it "lets dashboard groups see usage but not keys" do
        staff = Fabricate(:user)
        staff_group = Fabricate(:group).tap { |g| g.add(staff) }
        SiteSetting.discourse_apim_dashboard_groups = staff_group.id.to_s
        sign_in(staff)

        get "/apim/keys/#{key("free-customer").id}.json", params: { days: 30 }
        expect(response.status).to eq(200)
        post "/apim/keys/#{key("free-customer").id}/reveal.json"
        expect(response.status).to eq(404)

        sign_in(lookalike)
        get "/apim/keys/#{key("free-customer").id}.json", params: { days: 30 }
        expect(response.status).to eq(404)
        get "/apim/keys/#{key("free-customer").id}/usage.csv"
        expect(response.status).to eq(404)
      end
    end

    context "when there's a problem with an API" do
      let(:api_problems) { page(username: jane.username)["keys"].sole["api_problems"] }

      before do
        freeze_time Time.utc(2026, 12, 24, 14, 30)
        azure.add_account("jane", email: jane.email)
        azure.add_api("maps", path: "maps")
        sync
        add_api_usage(0, calls: 200, failed: 50, keys_failed: 4)
        add_api_usage(0, api: "maps", calls: 200, failed: 50, keys_failed: 4)
        sign_in(jane)
      end

      it "says what's happened to the ones they can use, but not how much anyone else does" do
        expect(api_problems).to eq(
          [
            {
              "api" => "Growth API",
              "kind" => "failing",
              "from" => "2026-12-24",
              "failed_share" => 0.25,
              "average_ms" => 40.0,
              "usual_ms" => nil,
              "to_blame" => false,
            },
          ],
        )
      end

      it "says when that's why theirs are going wrong" do
        add_errors("free-jane", 0, 10)

        expect(api_problems.sole).to include("to_blame" => true)
      end

      it "says nothing about one that's over" do
        DiscourseApim::ApiUsage.where(api_azure_id: "growth").update_all(date: 1.day.ago)
        add_api_usage(0)

        expect(api_problems).to be_empty
      end

      it "says nothing if the key doesn't work, or your team would rather not" do
        SiteSetting.discourse_apim_show_api_problems = false
        expect(api_problems).to be_empty

        SiteSetting.discourse_apim_show_api_problems = true
        key("free-jane").update!(state: "suspended")
        expect(page(username: jane.username)["keys"].sole["api_problems"]).to be_empty
      end
    end
  end

  describe "#create" do
    before { sync }

    it "refuses plans that need approval, are unpublished, hidden or don't exist" do
      azure.add_product("draft", approval: false, published: false)
      azure.add_product("secret", approval: false)
      DiscourseApim::Sync.new.catalogue
      DiscourseApim::Plan.find_by(azure_id: "secret").update!(hidden: true)

      %w[paid draft secret nonsense].each do |plan|
        sign_up(jane, plan: plan)
        expect(response.status).to eq(404)
      end
      expect(azure.users).to be_empty
    end

    it "can't be done for someone else" do
      sign_in(admin)
      post "/apim/keys.json", params: { username: jane.username, plan_id: "free" }

      expect(response.status).to eq(404)
    end

    it "asks which organisation it's for, and what they'll do with it" do
      [{ organisation: " " }, { purpose: "" }].each do |missing|
        sign_up(jane, **missing)
        expect(response.status).to eq(422)
      end
      sign_up(jane, organisation: "a" * 201)
      expect(response.status).to eq(422)
      expect(azure.users).to be_empty

      sign_up(jane)
      expect(response.parsed_body["keys"].sole).to include(
        "organisation" => "Northshire Hospital",
        "purpose" => "Charts in our patient record",
      )
    end

    it "doesn't have to" do
      SiteSetting.discourse_apim_ask_purpose = false
      sign_up(jane, organisation: nil, purpose: nil)

      expect(response.status).to eq(201)
      expect(DiscourseApim::Key.sole).to have_attributes(organisation: nil, purpose: nil)
    end

    it "gives you one key per plan" do
      2.times { sign_up(jane) }

      expect(azure.subscriptions.size).to eq(1)
      expect(response.parsed_body["keys"].size).to eq(1)
      expect(response.parsed_body["plans"]).to be_empty
    end

    it "leaves alone a key that's been taken off the plan, and gives you another" do
      azure.add_account(old_id, email: jane.email, scope: "/apis/growth")
      sync

      2.times { sign_up(jane) }

      expect(response.status).to eq(201)
      expect(references(jane)).to contain_exactly("free-#{old_id}", /\Afree-#{old_id}-\h{8}\z/)
      expect(azure.find_subscription(sid: "free-#{old_id}").dig("properties", "scope")).to eq(
        "/apis/growth",
      )
    end

    context "when your team has chosen someone else for the key in your name" do
      let(:contact) { Fabricate(:user, email: "it@clinic.example") }

      before do
        azure.add_account("clinic", email: "it@clinic.example")
        sync
      end

      it "leaves it with them, and gives you another" do
        key("free-clinic").update!(user: jane, assigned: true, organisation: "Jane's clinic")

        sign_up(contact)

        expect(response.status).to eq(201)
        expect(key("free-clinic")).to have_attributes(user: jane, organisation: "Jane's clinic")
        expect(references(contact)).to contain_exactly(/\Afree-clinic-\h{8}\z/)
      end

      it "keeps it for them if they've been invited, and gives you another" do
        invite = Fabricate(:invite, email: "jo@clinic.example")
        key("free-clinic").update!(invited_email: invite.email, invited_by: invite.invited_by)

        sign_up(contact)

        expect(key("free-clinic")).to have_attributes(owner: nil, invited_email: invite.email)
        expect(references(contact)).to contain_exactly(/\Afree-clinic-\h{8}\z/)
      end
    end

    it "doesn't reactivate a suspended key, even one suspended since our last update" do
      sign_up(jane)
      azure.subscriptions.values.sole["properties"]["state"] = "suspended"
      DiscourseApim::Key.delete_all

      sign_up(jane)

      expect(response.status).to eq(403)
      expect(azure.subscriptions.values.sole["properties"]["state"]).to eq("suspended")
    end

    it "is for admins only on behalf of a group, on any plan" do
      group = Fabricate(:group, name: "customer")
      group.add(jane)
      sign_in(jane)
      post "/apim/keys.json", params: { group_name: "customer", plan_id: "free" }
      expect(response.status).to eq(404)

      sign_in(admin)
      post "/apim/keys.json", params: { group_name: "customer", plan_id: "paid" }
      expect(response.status).to eq(201)
      expect(DiscourseApim::Key.sole.group).to eq(group)
    end
  end

  describe "#update" do
    let(:path) { "/apim/keys/#{key("free-#{old_id}").id}.json" }

    before do
      azure.add_account(old_id, email: jane.email)
      sync
    end

    it "is up to whoever owns it" do
      sign_in(jane)
      put path, params: { organisation: "Clinic", purpose: " Charts ", arrangement: "paying" }
      expect(response.parsed_body["key"]).to eq("organisation" => "Clinic", "purpose" => "Charts")
      expect(key("free-#{old_id}").arrangement).to be_nil

      put path, params: { purpose: "a" * 2001 }
      expect(response.status).to eq(422)

      [lookalike, admin].each do |user|
        sign_in(user)
        put path, params: { purpose: "Mine" }
        expect(response.status).to eq(404)
      end
      expect(key("free-#{old_id}").purpose).to eq("Charts")
    end

    it "is up to a group's owners, if it has any" do
      member = Fabricate(:user)
      group = Fabricate(:group, users: [member]).tap { |g| g.add_owner(jane) }
      key("free-#{old_id}").update!(user: nil, group: group, assigned: true)

      { member => 404, jane => 200 }.each do |user, status|
        sign_in(user)
        put path, params: { purpose: "Charts" }
        expect(response.status).to eq(status)
      end
    end

    it "never keeps an API key that's pasted in" do
      sign_in(jane)
      post path.sub(".json", "/reveal.json")
      put path, params: { purpose: "Charts, with #{response.parsed_body["current"]}" }

      expect(key("free-#{old_id}").purpose).to eq("Charts, with [API key removed]")
    end
  end

  describe "#export" do
    it "exports usage" do
      azure.add_account(old_id, email: jane.email)
      azure.record("free-#{old_id}", Time.now.utc, success: 5, blocked: 1)
      sync
      sign_in(jane)

      get "/apim/keys/#{key("free-#{old_id}").id}/usage.csv"

      expect(response.body.lines.last).to eq("#{Time.now.utc.to_date.iso8601},5,1,0,0\n")
    end
  end

  describe "#try" do
    fab!(:jane) { Fabricate(:user, email: "jane@example.org") }

    let(:jane_key) { key("free-jane") }
    let(:address) { "https://example.azure-api.net/growth/v1/areas/SW1A%201AA/scores" }

    before do
      set_up_apim
      azure.add_api("other", path: "other")
      azure.add_account("jane", email: jane.email)
      azure.add_endpoint(
        "growth",
        "post",
        "/areas/{postcode}/scores",
        id: "scores",
        parameters: [
          { name: "postcode", in: "path", required: true },
          { name: "year", in: "query", required: true },
          { name: "limit", in: "query" },
          { name: "X-Note", in: "header" },
          { name: "subscription-key", in: "header" },
        ],
        requestBody: {
          content: {
            "application/json" => {
            },
          },
        },
      )
      azure.add_endpoint("growth", "post", "/start", id: "start")
      azure.add_endpoint("other", "get", "/", id: "root")
      DiscourseApim::Sync.new.catalogue
      sync
      DiscourseApim::Operation.update_all(try_it: true)
      sign_in(jane)
    end

    def try(key: jane_key, api: "growth", endpoint: "scores", **wanted)
      wanted = { parameters: { postcode: "SW1A 1AA", year: 2019 }, body: "{}", **wanted }
      post "/apim/keys/#{key.id}/try.json",
           params: { api: api, endpoint: endpoint, **wanted }.to_json,
           headers: {
             "CONTENT_TYPE" => "text/plain",
           }
      response.parsed_body
    end

    it "makes the call with their key, and shows what came back" do
      call =
        stub_request(:post, "#{address}?year=2019").with(
          body: '{"a": 1}',
          headers: {
            "Subscription-Key" => azure.secret("free-jane"),
            "Content-Type" => "application/json",
            "X-Note" => "hello",
          },
        ).to_return(
          status: 200,
          headers: {
            "Content-Type" => "application/json",
          },
          body: { score: 3, sent: { key: azure.secret("free-jane") } }.to_json,
        )
      parameters = {
        "postcode" => "SW1A 1AA",
        "year" => 2019,
        "X-Note" => "hello",
        # These aren't theirs to choose
        "subscription-key" => "someone else's",
        "unknown" => "x",
      }
      result = try(parameters: parameters, body: '{"a": 1}')

      expect(call).to have_been_requested.once
      expect(result).to include("status" => 200, "milliseconds" => a_kind_of(Integer))
      # Without the key, for APIs that send back what they were sent
      expect(JSON.parse(result["body"])).to eq("score" => 3, "sent" => { "key" => "YOUR_KEY" })
      expect(result).not_to include("advice")
    end

    it "explains errors in the same way as for their own calls" do
      stub_request(:post, "#{address}?year=2019").to_return(status: 422, body: "Too short")

      expect(try).to include(
        "status" => 422,
        "body" => "Too short",
        "title" => I18n.t("discourse_apim.causes.invalid.title"),
      )
    end

    it "sends the API's version, and a length even with nothing to send" do
      DiscourseApim::Api.find_by(azure_id: "growth").update!(
        version_header: "X-Version: v2",
        version_query: "api-version=2",
      )
      call =
        stub_request(:post, "https://example.azure-api.net/growth/v1/start?api-version=2").with(
          headers: {
            "X-Version" => "v2",
            "Content-Length" => "0",
          },
        )

      expect(try(endpoint: "start")["status"]).to eq(200)
      expect(call).to have_been_requested
    end

    it "only shows the start of a long response, and not what isn't text" do
      stub_request(:post, "#{address}?year=2019").to_return(
        { status: 200, body: "é" * 200_000 },
        { status: 200, headers: { "Content-Type" => "image/png" }, body: "\x89PNG\xFF".b },
      )

      long = try
      expect(long).to include("cut_short" => true)
      expect(long["body"].bytesize).to be_between(100_000, 210_000)
      expect(try).to include("bytes" => 5, "content_type" => "image/png")
    end

    it "says so if there's no answer" do
      stub_request(:post, "#{address}?year=2019").to_timeout

      try
      expect(response.status).to eq(422)
      expect(response.parsed_body["errors"].first).to include("didn't answer")
    end

    it "doesn't connect to private addresses, and says what an admin can do about it" do
      FinalDestination::TestHelper.stub_to_fail { try }

      expect(response.status).to eq(422)
      expect(response.parsed_body["errors"].first).to include(
        "example.azure-api.net",
        "allowed internal hosts",
      )
    end

    it "doesn't call an address that isn't a normal web one" do
      call = stub_request(:post, /10\.0\.0\.5/)
      DiscourseApim::Api.find_by(azure_id: "growth").update!(base_url: "https://10.0.0.5/growth/v1")

      try
      expect(response.status).to eq(422)
      expect(call).not_to have_been_requested
    end

    it "doesn't call anything if a value is missing, or would lead somewhere else" do
      expect(try(parameters: { postcode: "SW1A 1AA" })["errors"]).to eq(["Fill in year first."])
      expect(try(parameters: { postcode: "..", year: 1 })["errors"].first).to include("postcode")
      note = "a\r\nX-Other: b"
      try(parameters: { "postcode" => "x", "year" => 1, "X-Note" => note })
      expect(response.status).to eq(422)

      call = stub_request(:post, %r{\Ahttps://example.azure-api.net/growth/v1/areas/[^/]+/scores\?})
      try(parameters: { postcode: "../../admin?x=#", year: "1&y=2" })
      expect(call).to have_been_requested.once
    end

    it "only lets people use their own working keys, for what they're for" do
      azure.add_account("sam", email: "sam@example.org")
      sync

      try(key: key("free-sam"))
      expect(response.status).to eq(404)
      try(api: "other", endpoint: "root")
      expect(response.status).to eq(404)
      try(endpoint: "nothing")
      expect(response.status).to eq(404)

      jane_key.update!(state: "suspended")
      try
      expect(response.status).to eq(403)
    end

    it "is only for endpoints an admin has allowed it for, except for admins" do
      DiscourseApim::Operation.update_all(try_it: false)
      try
      expect(response.status).to eq(403)

      jane_key.update!(user: admin, assigned: true)
      stub_request(:post, "#{address}?year=2019")
      sign_in(admin)
      expect(try["status"]).to eq(200)
    end

    it "has a limit on how often" do
      RateLimiter.enable
      stub_request(:post, "#{address}?year=2019")
      20.times { try }
      expect(response.status).to eq(200)
      try
      expect(response.status).to eq(429)
    end

    it "doesn't log what they sent" do
      stub_request(:post, "#{address}?year=2019")
      logged = []
      ActiveSupport::Notifications.subscribed(
        ->(event) { logged << event.payload[:params].to_json },
        "start_processing.action_controller",
      ) { try(body: '{"name": "a real person"}') }

      expect(response.status).to eq(200)
      expect(logged.sole).to include("try")
      expect(logged.sole).not_to match(/a real person|SW1A/)
    end
  end

  describe "#reveal" do
    before do
      SiteSetting.discourse_apim_confirm_before_showing_keys = true
      azure.add_account(old_id, email: jane.email)
      sync
      jane.update!(created_at: 1.day.ago, password: "correct horse battery")
      sign_in(jane)
    end

    it "is needed before a key is shown" do
      path = "/apim/keys/#{key("free-#{old_id}").id}/reveal.json"
      post path
      expect(response.parsed_body).to eq("confirm_session" => true)

      post "/u/confirm-session.json", params: { password: "correct horse battery" }
      post path
      expect(response.parsed_body["current"]).to eq(azure.secret("free-#{old_id}"))
      expect(response.headers["Cache-Control"]).to include("no-store")
    end

    it "is skipped where people can't have a password" do
      SiteSetting.enable_local_logins = false
      post "/apim/keys/#{key("free-#{old_id}").id}/reveal.json"

      expect(response.parsed_body["current"]).to be_present
    end
  end

  describe "#finish_replacement" do
    let(:sid) { "free-#{old_id}" }
    let(:path) { "/apim/keys/#{key(sid).id}" }

    before do
      azure.add_account(old_id, email: jane.email)
      sync
      sign_in(jane)
    end

    it "keeps the old key working until it's turned off" do
      post "#{path}/replacement.json"
      expect(response.parsed_body).to eq(
        "current" => azure.secret(sid, "primary", 0),
        "replacement" => azure.secret(sid, "secondary", 0),
      )
      expect(azure.replaced).to be_empty

      put "#{path}/replacement.json"
      expect(azure.replaced).to eq([[sid, "primary"]])

      post "#{path}/reveal.json"
      expect(response.parsed_body).to eq(
        "current" => azure.secret(sid, "secondary", 0),
        "replacement" => nil,
      )

      # and round again
      post "#{path}/replacement.json"
      expect(response.parsed_body["replacement"]).to eq(azure.secret(sid, "primary", 1))
    end

    it "ends the warning about a key that was posted" do
      leaked = -> do
        get "/apim/keys.json", params: { username: jane.username }
        response.parsed_body["keys"].sole["leaked"]
      end

      # Once they've seen it, they could post it
      post "#{path}/reveal.json"
      create_post(user: admin, raw: "This is their key: #{azure.secret(sid)}")
      expect(leaked.call).to include("seen" => false)

      post "#{path}/replacement.json"
      expect(leaked.call).to be_present
      put "#{path}/replacement.json"
      expect(leaked.call).to be_nil

      # It isn't about the new one, unless that's posted too
      create_post(user: admin, raw: "Is it #{azure.secret(sid, "secondary")} now?")
      expect(leaked.call).to be_present
    end

    it "can't turn a key off without handing out the new one first" do
      put "#{path}/replacement.json"

      expect(response.status).to eq(400)
      expect(azure.replaced).to be_empty
    end

    it "is up to a group's owners, if it has any" do
      group = Fabricate(:group)
      member = Fabricate(:user)
      group.add(member)
      key(sid).update!(user_id: nil, group_id: group.id, assigned: true)

      sign_in(member)
      post "#{path}/replacement.json"
      expect(response.status).to eq(200)

      group.add_owner(jane)
      put "#{path}/replacement.json"
      expect(response.status).to eq(403)
      expect(azure.replaced).to be_empty
    end
  end
end
