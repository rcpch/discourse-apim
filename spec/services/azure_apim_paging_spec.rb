# frozen_string_literal: true

require "uri"
require_relative "../../services/azure_apim"

RSpec.describe AzureAPIM do
  let(:apim) do
    AzureAPIM.new(service_name: "svc", subscription_id: "sub", resource_group_name: "rg")
  end
  let(:base) do
    "https://management.azure.com/subscriptions/sub/resourceGroups/rg/providers/Microsoft.ApiManagement/service/svc"
  end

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
      { "value" => [{ "n" => 1 }], "nextLink" => "#{base}/products?$skip=1" },
      { "value" => [{ "n" => 2 }], "nextLink" => "" },
    )

    expect(apim.list_products).to eq([{ "n" => 1 }, { "n" => 2 }])
    expect(apim).to have_received(:perform).twice
  end

  it "does not follow a nextLink to another host" do
    stub_pages({ "value" => [], "nextLink" => "https://example.com/steal" })

    expect { apim.list_products }.to raise_error(AzureAPIMError, /host/)
  end
end
