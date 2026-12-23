# frozen_string_literal: true

require_relative "../support/fake_azure"

# A mistake in a plugin's JavaScript can stop the whole site from loading
RSpec.describe "Core features" do
  let(:azure) { FakeAzure.new }

  before do
    enable_current_plugin
    set_up_apim
  end

  it_behaves_like "having working core features"
end
