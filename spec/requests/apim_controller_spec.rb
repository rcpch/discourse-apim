# frozen_string_literal: true

RSpec.describe ApimController do
  it "asks logged out visitors to log in" do
    get "/apim/users/someone.json"

    expect(response.status).to eq(403)
  end
end
