# frozen_string_literal: true

RSpec.describe DiscourseApim::AzureApim do
  let(:subscription_id) { "00000000-0000-0000-0000-000000000000" }
  let(:resource_group_name) { "rcpch-rg" }
  let(:service_name) { "rcpch-apim" }

  let(:apim) do
    DiscourseApim::AzureApim.new(
      service_name: service_name,
      subscription_id: subscription_id,
      resource_group_name: resource_group_name,
    )
  end

  let(:metadata_url) do
    "http://169.254.169.254/metadata/identity/oauth2/token" \
      "?api-version=2018-02-01&resource=https://management.azure.com/"
  end

  let(:arm_base_url) do
    "https://management.azure.com/subscriptions/#{subscription_id}" \
      "/resourceGroups/#{resource_group_name}" \
      "/providers/Microsoft.ApiManagement/service/#{service_name}"
  end

  describe ".instance" do
    before do
      SiteSetting.discourse_apim_azure_service_name = service_name
      SiteSetting.discourse_apim_azure_subscription_id = subscription_id
      SiteSetting.discourse_apim_azure_resource_group_name = resource_group_name
    end

    it "is only replaced when the settings change" do
      first = DiscourseApim::AzureApim.instance
      expect(DiscourseApim::AzureApim.instance).to equal(first)

      SiteSetting.discourse_apim_azure_service_name = "another"
      expect(DiscourseApim::AzureApim.instance).not_to equal(first)
    end
  end

  describe "#get_access_token" do
    it "uses the token from the VM's managed identity when there is one" do
      stub_request(:get, metadata_url).with(headers: { "Metadata" => "true" }).to_return(
        status: 200,
        body: { access_token: "imds-token", expires_in: "86399" }.to_json,
      )

      allow(apim).to receive(:access_token_from_cli)

      expect(apim.get_access_token).to eq("imds-token")
      # In production the CLI isn't installed, so using it would be a hard failure
      expect(apim).not_to have_received(:access_token_from_cli)
    end

    it "says exactly which private address that is, as Discourse won't connect to any otherwise" do
      FinalDestination::HTTP.expects(:start).with(
        "169.254.169.254",
        80,
        has_entry(ipaddr: "169.254.169.254"),
      )

      apim.access_token_from_managed_identity
    end

    it "falls back to the Azure CLI when there is no metadata service (eg. local dev)" do
      stub_request(:get, metadata_url).to_raise(Errno::EHOSTUNREACH)

      allow(apim).to receive(:`).with(/az account get-access-token/).and_return(
        { accessToken: "cli-token" }.to_json,
      )

      expect(apim.get_access_token).to eq("cli-token")
    end

    it "falls back to the Azure CLI when the metadata service has no identity to offer" do
      # What the IMDS returns when the VM has no managed identity assigned. Without
      # this the JSON parses fine but has no access_token, and we'd send `Bearer `.
      stub_request(:get, metadata_url).to_return(
        status: 400,
        body: { error: "invalid_request", error_description: "Identity not found" }.to_json,
      )

      allow(apim).to receive(:`).with(/az account get-access-token/).and_return(
        { accessToken: "cli-token" }.to_json,
      )

      expect(apim.get_access_token).to eq("cli-token")
    end

    it "only pays the metadata service timeout once, then remembers to use the CLI" do
      stub_request(:get, metadata_url).to_raise(Errno::EHOSTUNREACH)

      allow(apim).to receive(:`).with(/az account get-access-token/).and_return(
        { accessToken: "cli-token" }.to_json,
      )

      3.times { apim.get_access_token }

      expect(WebMock).to have_requested(:get, metadata_url).once
    end

    it "goes back to the managed identity after a blip when there is no CLI" do
      stub_request(:get, metadata_url).to_timeout.then.to_return(
        status: 200,
        body: { access_token: "imds-token" }.to_json,
      )
      allow(apim).to receive(:`).with(/az account get-access-token/).and_raise(Errno::ENOENT)

      expect { apim.get_access_token }.to raise_error(
        DiscourseApim::AzureApim::Error,
        /managed identity/,
      )
      expect(apim.get_access_token).to eq("imds-token")
    end

    describe "with a client secret, for sites outside Azure" do
      let(:apim) do
        DiscourseApim::AzureApim.new(
          service_name: service_name,
          subscription_id: subscription_id,
          resource_group_name: resource_group_name,
          tenant_id: "tenant",
          client_id: "client",
          client_secret: "s&cret",
        )
      end
      let(:token_url) { "https://login.microsoftonline.com/tenant/oauth2/v2.0/token" }

      it "uses it instead of looking for a managed identity" do
        stub_request(:post, token_url).with(
          body: {
            grant_type: "client_credentials",
            client_id: "client",
            client_secret: "s&cret",
            scope: "https://management.azure.com/.default",
          },
        ).to_return(status: 200, body: { access_token: "app-token" }.to_json)

        expect(apim.get_access_token).to eq("app-token")
      end

      it "passes on Azure's reason when it's refused, without the secret" do
        stub_request(:post, token_url).to_return(
          status: 401,
          body: {
            error: "invalid_client",
            error_description: "AADSTS7000222: The secret has expired.\r\nTrace ID: 1",
          }.to_json,
        )

        expect { apim.get_access_token }.to raise_error(DiscourseApim::AzureApim::Error) do |error|
          expect(error.message).to end_with("AADSTS7000222: The secret has expired.")
          expect(error.message).not_to include("s&cret", "Trace")
        end
      end
    end

    it "raises an actionable error when neither a managed identity nor the CLI is available" do
      stub_request(:get, metadata_url).to_raise(Errno::EHOSTUNREACH)

      # What you get when the Azure CLI isn't installed, or is installed but logged out.
      allow(apim).to receive(:`).with(/az account get-access-token/).and_return("")

      expect { apim.get_access_token }.to raise_error(
        DiscourseApim::AzureApim::Error,
        /managed identity/,
      )
    end
  end

  describe "#request" do
    before do
      stub_request(:get, metadata_url).to_return(
        status: 200,
        body: { access_token: "imds-token" }.to_json,
      )
    end

    it "calls Azure Resource Manager with a bearer token, not the retired direct API" do
      stub_request(:get, "#{arm_base_url}/products?api-version=2022-08-01").with(
        headers: {
          "Authorization" => "Bearer imds-token",
        },
      ).to_return(status: 200, body: { value: [{ "name" => "growth-charts" }] }.to_json)

      expect(apim.list_products).to eq([{ "name" => "growth-charts" }])
    end

    it "surfaces Azure's error code and message" do
      stub_request(:get, "#{arm_base_url}/products?api-version=2022-08-01").to_return(
        status: 403,
        body: {
          error: {
            code: "AuthorizationFailed",
            message: "The client does not have authorization to perform action.",
          },
        }.to_json,
      )

      expect { apim.list_products }.to raise_error(DiscourseApim::AzureApim::Error) do |error|
        expect(error.code).to eq("AuthorizationFailed")
        expect(error.message).to match(/does not have authorization/)
      end
    end

    it "never mistakes a failure for an empty list" do
      products = stub_request(:get, "#{arm_base_url}/products?api-version=2022-08-01")

      [
        { status: 503, body: "" },
        { status: 502, body: "<html>Bad gateway</html>" },
        { status: 200, body: "" },
      ].each do |response|
        products.to_return(response)
        expect { apim.list_products }.to raise_error(DiscourseApim::AzureApim::Error)
      end

      products.to_timeout
      expect { apim.list_products }.to raise_error(
        DiscourseApim::AzureApim::Error,
        /Could not connect/,
      )
    end

    # Azure returns bare XML for a policy unless we ask for JSON
    it "reads a product's policy" do
      stub_request(
        :get,
        "#{arm_base_url}/products/free/policies/policy?api-version=2022-08-01&format=xml",
      ).with(headers: { "Accept" => "application/json" }).to_return(
        status: 200,
        body: { properties: { value: "<policies />" } }.to_json,
      )

      expect(apim.product_policy(product: "free")).to eq("<policies />")
    end

    it "treats a product without a policy as having none" do
      stub_request(
        :get,
        "#{arm_base_url}/products/free/policies/policy?api-version=2022-08-01&format=xml",
      ).to_return(
        status: 404,
        body: { error: { code: "ResourceNotFound", message: "Not found" } }.to_json,
      )

      expect(apim.product_policy(product: "free")).to be_nil
    end

    it "can tell that there's no key with an ID" do
      url = "#{arm_base_url}/subscriptions/free-jane?api-version=2022-08-01"
      stub_request(:get, url).to_return(
        status: 404,
        body: { error: { code: "ResourceNotFound", message: "Not found" } }.to_json,
      )
      expect(apim.find_subscription(sid: "free-jane")).to be_nil

      stub_request(:get, url).to_return(status: 200, body: { name: "free-jane" }.to_json)
      expect(apim.find_subscription(sid: "free-jane")).to include("name" => "free-jane")
    end

    it "moves a key to another product, whatever state it's in" do
      move =
        stub_request(:patch, "#{arm_base_url}/subscriptions/free-jane?api-version=2022-08-01").with(
          headers: {
            "If-Match" => "*",
          },
          body: { properties: { scope: "/products/paid" } }.to_json,
        ).to_return(status: 200, body: { name: "free-jane" }.to_json)
      apim.move_subscription(sid: "free-jane", product: "paid")

      expect(move).to have_been_requested
    end

    it "turns a key off, without asking Azure to email anybody" do
      suspend =
        stub_request(:patch, "#{arm_base_url}/subscriptions/free-jane?api-version=2022-08-01").with(
          headers: {
            "If-Match" => "*",
          },
          body: { properties: { state: "suspended" } }.to_json,
        ).to_return(status: 200, body: { name: "free-jane" }.to_json)
      apim.change_subscription_state(sid: "free-jane", state: "suspended")

      expect(suspend).to have_been_requested
    end

    it "gets an API's OpenAPI document" do
      stub_request(
        :get,
        "#{arm_base_url}/apis/places?api-version=2022-08-01&export=true&format=openapi%2Bjson",
      ).to_return(
        status: 200,
        body: { properties: { format: "openapi+json", value: { openapi: "3.0.1" } } }.to_json,
      )

      expect(apim.api_definition(api: "places")).to eq("openapi" => "3.0.1")
    end

    it "refuses to silently truncate a paginated response" do
      stub_request(
        :get,
        "#{arm_base_url}/users/jane/subscriptions?api-version=2022-08-01",
      ).to_return(
        status: 200,
        body: {
          value: [],
          nextLink: "#{arm_base_url}/users/jane/subscriptions?$skip=1000",
        }.to_json,
      )

      expect { apim.list_subscriptions_for_user(user: "jane") }.to raise_error(
        DiscourseApim::AzureApim::Error,
        /nextLink/,
      )
    end
  end

  describe "reading the logs" do
    let(:logs_url) do
      "https://api.loganalytics.azure.com/v1#{arm_base_url.delete_prefix("https://management.azure.com")}/query"
    end

    before do
      stub_request(:get, metadata_url).to_return(body: { access_token: "arm-token" }.to_json)
      stub_request(
        :get,
        metadata_url.sub("https://management.azure.com/", "https://api.loganalytics.io"),
      ).to_return(body: { access_token: "logs-token" }.to_json)
    end

    def stub_logs(**response)
      stub_request(:post, logs_url).with(
        headers: {
          "Authorization" => "Bearer logs-token",
        },
      ).to_return(**response)
    end

    def table(rows)
      columns = rows.first.keys.map { |name| { name: name } }
      {
        body: {
          tables: [{ name: "PrimaryResult", columns: columns, rows: rows.map(&:values) }],
        }.to_json,
      }
    end

    it "uses a token of its own, without mixing up the two" do
      row = { "key" => "free-jane", "starts_at" => "2026-12-01T00:00:00Z", "success" => 3 }
      logs = stub_logs(**table([row]))
      stub_request(:get, "#{arm_base_url}/products?api-version=2022-08-01").with(
        headers: {
          "Authorization" => "Bearer arm-token",
        },
      ).to_return(body: { value: [] }.to_json)

      2.times do
        rows =
          apim.usage(from: Time.utc(2026, 12, 1), to: Time.utc(2026, 12, 2, 9, 30), hourly: false)
        expect(rows).to eq([row])
        expect(apim.list_products).to eq([])
      end
      expect(
        logs.with do |request|
          request.body.include?("datetime(2026-12-01T00:00:00Z)") &&
            request.body.include?("datetime(2026-12-02T09:30:00Z)")
        end,
      ).to have_been_requested.twice
    end

    it "asks why calls went wrong, but not who for" do
      row = { "key" => "free-jane", "code" => 422, "calls" => 3 }
      logs = stub_logs(**table([row]))

      from, to = Time.utc(2026, 12, 1), Time.utc(2026, 12, 2)
      expect(apim.call_errors(from: from, to: to)).to eq([row])
      expect(
        logs.with do |request|
          request.body.include?("datetime(2026-12-01T00:00:00Z)") && request.body.exclude?("Url") &&
            request.body.exclude?("CallerIpAddress") && request.body.exclude?("LastErrorMessage")
        end,
      ).to have_been_requested.once
    end

    it "asks how each API did, but not who called it" do
      row = {
        "api" => "places",
        "starts_at" => "2026-12-01T00:00:00Z",
        "calls" => 9,
        "failed" => 2,
      }
      logs = stub_logs(**table([row]))

      from, to = Time.utc(2026, 12, 1), Time.utc(2026, 12, 2)
      expect(apim.api_usage(from:, to:)).to eq([row])
      expect(
        logs.with do |request|
          query = JSON.parse(request.body)["query"]
          query.include?("datetime(2026-12-01T00:00:00Z)") && query.exclude?("Url") &&
            query.exclude?("CallerIpAddress") &&
            query.strip.end_with?("by api = ApiId, starts_at = bin(TimeGenerated, 1d)")
        end,
      ).to have_been_requested.once
    end

    it "compares where calls come from without asking where that is" do
      row = { "key" => "free-jane", "other" => "free-john", "share" => 0.9 }
      logs = stub_logs(**table([row]))

      expect(apim.matching_keys(from: Time.utc(2025, 12, 1))).to eq([row])
      expect(
        logs.with do |request|
          query = JSON.parse(request.body)["query"]
          query.include?("datetime(2025-12-01T00:00:00Z)") &&
            query.lines.grep(/summarize/).last.strip.end_with?("by key, other = key1")
        end,
      ).to have_been_requested.once
    end

    it "finds where they start" do
      stub_logs(**table([{ "first_call" => "2025-12-23T01:05:42.4992235Z" }]))

      expect(apim.first_logged_call).to be_within(1).of(Time.utc(2025, 12, 23, 1, 5, 42))
    end

    it "says what to do when there aren't any" do
      missing_table = {
        code: "BadArgumentError",
        message: "The request had some invalid properties",
        innererror: {
          code: "SemanticError",
          message: "A semantic error occurred.",
          innererror: {
            code: "SEM0100",
            message: "'where' operator: Failed to resolve table or column expression",
          },
        },
      }

      [
        table([{ "first_call" => nil }]),
        { status: 204 },
        { status: 400, body: { error: missing_table }.to_json },
      ].each do |response|
        stub_logs(**response)
        expect { apim.first_logged_call }.to raise_error(
          DiscourseApim::AzureApim::LogsError,
          /diagnostic setting/,
        )
      end
    end

    it "says what to do when it isn't allowed to read them" do
      error = { code: "InsufficientAccessError", message: "Insufficient access" }
      stub_logs(status: 403, body: { error: error }.to_json)

      expect { apim.first_logged_call }.to raise_error(
        DiscourseApim::AzureApim::LogsError,
        /Monitoring Reader/,
      )
    end

    it "can tell that apart from anything else going wrong" do
      stub_logs(status: 503, body: "")

      expect { apim.first_logged_call }.to raise_error(DiscourseApim::AzureApim::Error) do |error|
        expect(error).not_to be_a(DiscourseApim::AzureApim::LogsError)
      end
    end

    it "passes on Azure's own reason for anything else" do
      error = {
        code: "BadArgumentError",
        message: "The request had some invalid properties",
        innererror: {
          code: "SyntaxError",
          message: "Unexpected token",
        },
      }
      stub_logs(status: 400, body: { error: error }.to_json)

      expect { apim.query_logs("nonsense") }.to raise_error(
        DiscourseApim::AzureApim::Error,
        "The request had some invalid properties (Unexpected token)",
      )
    end
  end

  describe "reading Azure's reports" do
    before do
      stub_request(:get, metadata_url).to_return(body: { access_token: "arm-token" }.to_json)
    end

    def report(name, **query)
      stub_request(:get, "#{arm_base_url}/reports/#{name}").with(
        query: {
          "api-version" => "2022-08-01",
          **query,
        },
      )
    end

    def counts(total, **details)
      {
        callCountSuccess: total - 3,
        callCountBlocked: 1,
        callCountFailed: 0,
        callCountOther: 2,
        callCountTotal: total,
        apiTimeAvg: 20.5,
        **details,
      }
    end

    let(:calls) do
      {
        "success" => 7,
        "blocked" => 1,
        "failed" => 0,
        "other" => 2,
        "average_ms" => 20.5,
        "key" => "free-jane",
        "starts_at" => "2026-12-01T09:00:00Z",
        "last_call" => "2026-12-01T09:00:00Z",
      }
    end

    it "gets every key's calls in an hour, leaving out the ones that weren't used" do
      report(
        "bySubscription",
        "$filter" =>
          "timestamp ge datetime'2026-12-01T09:00:00' and timestamp le datetime'2026-12-01T09:59:59'",
      ).to_return(
        body: {
          value: [
            counts(10, subscriptionId: "/subscriptions/free-jane"),
            { subscriptionId: "/subscriptions/free-john", callCountTotal: 0 },
          ],
        }.to_json,
      )

      rows = apim.reported_usage(from: Time.utc(2026, 12, 1, 9), to: Time.utc(2026, 12, 1, 10))
      expect(rows).to eq([calls])
    end

    it "gets one key's calls by the hour or day" do
      { true => "PT1H", false => "P1D" }.each do |hourly, interval|
        report(
          "byTime",
          "interval" => interval,
          "$filter" =>
            "timestamp ge datetime'2026-12-01T00:00:00' and timestamp le datetime'2026-12-02T09:29:59' " \
              "and subscriptionId eq 'free-jane'",
        ).to_return(body: { value: [counts(10, timestamp: "2026-12-01T09:00:00Z")] }.to_json)

        rows =
          apim.reported_history(
            key: "free-jane",
            from: Time.utc(2026, 12, 1),
            to: Time.utc(2026, 12, 2, 9, 30),
            hourly: hourly,
          )
        expect(rows).to eq([calls])
      end
    end

    it "gets how long each API took in a day, but not what the reports say about failures" do
      report(
        "byApi",
        "$filter" =>
          "timestamp ge datetime'2026-12-01T00:00:00' and timestamp le datetime'2026-12-01T23:59:59'",
      ).to_return(
        body: {
          value: [counts(10, apiId: "/apis/places"), { apiId: "/apis/echo", callCountTotal: 0 }],
        }.to_json,
      )

      rows = apim.reported_api_usage(from: Time.utc(2026, 12, 1), to: Time.utc(2026, 12, 2))
      expect(rows).to eq(
        [
          {
            "api" => "places",
            "starts_at" => "2026-12-01T00:00:00Z",
            "calls" => 10,
            "average_ms" => 20.5,
          },
        ],
      )
    end

    it "gets the same for one API by day" do
      report(
        "byTime",
        "interval" => "P1D",
        "$filter" =>
          "timestamp ge datetime'2026-12-01T00:00:00' and timestamp le datetime'2026-12-02T09:29:59' " \
            "and apiId eq 'places'",
      ).to_return(body: { value: [counts(10, timestamp: "2026-12-02T00:00:00Z")] }.to_json)

      rows =
        apim.reported_api_history(
          api: "places",
          from: Time.utc(2026, 12, 1),
          to: Time.utc(2026, 12, 2, 9, 30),
        )
      expect(rows.sole).to include("api" => "places", "starts_at" => "2026-12-02T00:00:00Z")
    end

    it "waits when Azure asks it to, but not for ever" do
      throttled = {
        status: 429,
        headers: {
          "Retry-After" => "7",
        },
        body: { error: { code: "SubscriptionRequestsThrottled", message: "Slow down" } }.to_json,
      }
      requests = stub_request(:get, %r{/reports/bySubscription})
      requests.to_return(throttled, throttled, { body: { value: [] }.to_json })
      period = { from: Time.utc(2026, 12, 1), to: Time.utc(2026, 12, 2) }

      apim.expects(:sleep).with(7).twice
      expect(apim.reported_usage(**period)).to eq([])

      requests.to_return(throttled)
      apim.expects(:sleep).with(7).times(5)
      expect { apim.reported_usage(**period) }.to raise_error(
        DiscourseApim::AzureApim::Error,
        "Slow down",
      )
    end
  end
end
