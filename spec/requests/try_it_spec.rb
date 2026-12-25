# frozen_string_literal: true

require_relative "../support/fake_azure"

RSpec.describe "Trying an endpoint" do
  fab!(:jane) { Fabricate(:user, email: "jane@example.org") }
  fab!(:admin)

  let(:azure) { FakeAzure.new }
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
