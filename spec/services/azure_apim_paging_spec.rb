# frozen_string_literal: true

require "uri"
require_relative "../../services/azure_apim"

RSpec.describe AzureAPIM do
  let(:apim) { AzureAPIM.new(service_name: "svc", subscription_id: "sub", resource_group_name: "rg") }
  let(:base) { "https://management.azure.com/subscriptions/sub/resourceGroups/rg/providers/Microsoft.ApiManagement/service/svc" }

  # Discourse's spec helpers shadow rspec-mocks' stub_const with a version
  # that takes (target, const, value) and a block to run while stubbed
  around do |example|
    url_helper = Module.new { def self.encode_and_parse(url) = URI.parse(url) }
    stub_const(Object, :UrlHelper, url_helper) { example.run }
  end

  def stub_pages(*pages)
    allow(apim).to receive(:perform).and_return(*pages)
  end

  it "treats an empty nextLink as the last page" do
    stub_pages({ "value" => [{ "a" => 1 }], "nextLink" => "" })

    expect(apim.request(Net::HTTP::Get, "products")).to eq([{ "a" => 1 }])
  end

  it "still raises on an unexpected next page when not following pages" do
    stub_pages({ "value" => [], "nextLink" => "#{base}/products?page=2" })

    expect { apim.request(Net::HTTP::Get, "products") }.to raise_error(AzureAPIMError, /nextLink/)
  end

  it "follows every page when asked" do
    stub_pages(
      { "value" => [{ "n" => 1 }], "nextLink" => "#{base}/reports/bySubscription?$skip=1" },
      { "value" => [{ "n" => 2 }], "nextLink" => "" }
    )

    expect(apim.usage_by_subscription_since(start_time: Time.utc(2026, 1, 1))).to eq([{ "n" => 1 }, { "n" => 2 }])
    expect(apim).to have_received(:perform).twice
  end

  it "won't follow a nextLink to another host" do
    stub_pages({ "value" => [], "nextLink" => "https://example.com/steal" })

    expect { apim.usage_by_subscription_since(start_time: Time.utc(2026, 1, 1)) }.to raise_error(AzureAPIMError, /host/)
  end
end
