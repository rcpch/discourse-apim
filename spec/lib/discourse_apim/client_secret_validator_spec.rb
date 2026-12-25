# frozen_string_literal: true

RSpec.describe DiscourseApim::ClientSecretValidator do
  it "asks for whatever Azure needs to go with the secret" do
    SiteSetting.discourse_apim_azure_tenant_id = "tenant"

    expect { SiteSetting.discourse_apim_azure_client_secret = "secret" }.to raise_error(
      Discourse::InvalidParameters,
      /Fill in 'Discourse apim azure client ID' first/,
    )

    SiteSetting.discourse_apim_azure_client_id = "client"
    SiteSetting.discourse_apim_azure_client_secret = "secret"
    expect(SiteSetting.discourse_apim_azure_client_secret).to eq("secret")
  end

  it "always lets it be cleared" do
    expect { SiteSetting.discourse_apim_azure_client_secret = "" }.not_to raise_error
  end
end
