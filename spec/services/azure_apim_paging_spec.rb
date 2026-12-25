# frozen_string_literal: true

RSpec.describe DiscourseApim::AzureApim do
  let(:apim) do
    DiscourseApim::AzureApim.new(
      service_name: "svc",
      subscription_id: "sub",
      resource_group_name: "rg",
    )
  end
  let(:base) do
    "https://management.azure.com/subscriptions/sub/resourceGroups/rg/providers/Microsoft.ApiManagement/service/svc"
  end

  def stub_pages(*pages)
    allow(apim).to receive(:perform).and_return(*pages)
  end

  it "treats an empty nextLink as the last page" do
    stub_pages({ "value" => [{ "a" => 1 }], "nextLink" => "" })

    expect(apim.request(:get, "products")).to eq([{ "a" => 1 }])
  end

  it "still raises on an unexpected next page when not following pages" do
    stub_pages({ "value" => [], "nextLink" => "#{base}/products?page=2" })

    expect { apim.request(:get, "products") }.to raise_error(
      DiscourseApim::AzureApim::Error,
      /nextLink/,
    )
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

    expect { apim.list_products }.to raise_error(DiscourseApim::AzureApim::Error, /host/)
  end
end
