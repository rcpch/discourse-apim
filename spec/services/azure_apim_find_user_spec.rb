# frozen_string_literal: true

RSpec.describe DiscourseApim::AzureApim do
  let(:apim) do
    DiscourseApim::AzureApim.new(service_name: "s", subscription_id: "1", resource_group_name: "g")
  end

  before { apim.stubs(:get_access_token).returns("token") }

  def stub_users(value)
    stub_request(:get, %r{/service/s/users\?}).to_return(body: { value: value }.to_json)
  end

  it "escapes the email address when searching by it" do
    stub_users([])

    apim.find_user_by_email(email: "o'neil+api&x@example.com")

    expect(WebMock).to have_requested(:get, %r{/service/s/users}).with(
      query: {
        "$filter" => "email eq 'o''neil+api&x@example.com'",
        "api-version" => "2022-08-01",
      },
    )
  end

  it "only returns an exact match" do
    stub_users([{ "name" => "a", "properties" => { "email" => "jane7smith@example.com" } }])

    expect(apim.find_user_by_email(email: "jane.smith@example.com")).to be_nil
  end
end
