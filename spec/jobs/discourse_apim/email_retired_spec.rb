# frozen_string_literal: true

require_relative "../../support/fake_azure"

RSpec.describe Jobs::DiscourseApim::EmailRetired do
  describe "#execute" do
    subject(:execute) { described_class.new.execute(args) }

    fab!(:admin)

    let(:azure) { FakeAzure.new }
    let(:clinic_key) { key("free-clinic") }
    let(:idle_check) { ask_if_needed(clinic_key, by: admin, email: "it@clinic.example") }
    let(:notice) do
      clinic_key.notices.suspended.create!(reason: "Nobody's been using it.", user: admin)
    end
    # Discourse gives a job its arguments with string keys
    let(:args) { { idle_check_id: idle_check.id }.with_indifferent_access }
    let(:sent) { ActionMailer::Base.deliveries.sole }

    before do
      set_up_apim
      azure.add_account("clinic", email: "it@clinic.example")
      sync
      clinic_key.update!(state: "suspended")
      idle_check.resolve("unanswered", notice:)
      ActionMailer::Base.deliveries.clear
    end

    it "says why their key's been turned off, with a link to turn it back on" do
      execute

      expect(sent).to have_attributes(
        to: ["it@clinic.example"],
        subject: include("Your API key has been turned off"),
      )
      expect(sent.text_part.body.to_s).to include(
        "We've turned off your API key (Free, for Growth API)",
        "Nobody's been using it.",
        "you can turn it back on yourself",
        "#{Discourse.base_url}/apim/unused-keys/#{idle_check.token}",
      )
    end

    it "says nothing if it's already been turned back on" do
      notice.update!(resolved_at: Time.now)
      clinic_key.update!(state: "active")
      execute

      expect(ActionMailer::Base.deliveries).to be_empty
    end

    it "says nothing if the key's been deleted" do
      clinic_key.destroy!
      execute

      expect(ActionMailer::Base.deliveries).to be_empty
    end
  end
end
