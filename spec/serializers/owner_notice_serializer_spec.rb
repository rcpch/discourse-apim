# frozen_string_literal: true

require_relative "../support/fake_azure"

RSpec.describe DiscourseApim::OwnerNoticeSerializer do
  fab!(:admin)
  fab!(:jo) { Fabricate(:user, email: "jo@clinic.example") }

  let(:azure) { FakeAzure.new }
  let(:notice) do
    key("free-clinic").notices.suspended.create!(reason: "Your contract has ended", user: admin)
  end

  before do
    set_up_apim
    azure.add_account("clinic", email: jo.email)
    sync
  end

  def json_for(viewer)
    described_class.new(notice, scope: viewer.guardian, root: false).as_json
  end

  describe "#username" do
    it "says who on your team it was" do
      expect(json_for(admin)).to include(username: admin.username)
    end

    it "is nil if they've left since" do
      notice.update_columns(user_id: 0)

      expect(json_for(admin)).to include(username: nil)
    end

    it "isn't there for customers, who can see everything else" do
      expect(json_for(jo)).to include(kind: "suspended", reason: "Your contract has ended")
      expect(json_for(jo)).not_to have_key(:username)
    end
  end
end
