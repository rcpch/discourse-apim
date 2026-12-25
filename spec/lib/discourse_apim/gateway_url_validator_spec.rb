# frozen_string_literal: true

RSpec.describe DiscourseApim::GatewayUrlValidator do
  it "allows secure addresses, or none" do
    [
      "https://api.example.com",
      "https://api.example.com/",
      "https://example.com:8443/apis",
      "",
    ].each do |url|
      SiteSetting.discourse_apim_gateway_url = url
      expect(SiteSetting.discourse_apim_gateway_url).to eq(url)
    end
  end

  it "doesn't allow anything that people couldn't safely send their keys to" do
    [
      "http://api.example.com",
      "api.example.com",
      "https://",
      "https://localhost",
      "https://user:password@api.example.com",
      "https://api.example.com?a=1",
      "https://api.example.com#top",
      "https://api example.com",
      "javascript:alert(1)",
    ].each do |url|
      expect { SiteSetting.discourse_apim_gateway_url = url }.to raise_error(
        Discourse::InvalidParameters,
        %r{starts with https://},
      )
    end
  end
end
