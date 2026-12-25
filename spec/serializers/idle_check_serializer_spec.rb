# frozen_string_literal: true

require_relative "../support/fake_azure"

RSpec.describe DiscourseApim::IdleCheckSerializer do
  fab!(:admin)
  fab!(:jo) { Fabricate(:user, email: "jo@clinic.example") }

  let(:azure) { FakeAzure.new }
  let(:clinic_key) { key("free-clinic") }
  let(:idle_check) { ask_if_needed(clinic_key, by: admin, due_on: Date.new(2027, 1, 22)) }

  before do
    freeze_time Time.utc(2026, 12, 25, 14, 30)
    set_up_apim
    azure.add_account("clinic", email: jo.email)
    sync
  end

  def json_for(viewer)
    described_class.new(idle_check.reload, scope: viewer.guardian, root: false).as_json
  end

  describe "#state" do
    it "says whether they've still got time to answer" do
      expect(json_for(jo)).to include(state: "waiting", due_on: Date.new(2027, 1, 22))

      freeze_time Time.utc(2027, 1, 23, 0, 5)
      expect(json_for(jo)).to include(state: "overdue")
    end

    it "says whether they've kept the key" do
      idle_check.resolve("kept")

      expect(json_for(jo)).to include(state: "kept", resolved_at: eq_time(Time.now))
    end

    it "says if this is why it's off, until somebody does something else about it" do
      clinic_key.update!(state: "suspended")
      notice = clinic_key.notices.suspended.create!(reason: "Unused", user: admin)
      idle_check.resolve("unanswered", notice:)
      expect(json_for(jo)).to include(state: "turned_off")

      notice.update!(resolved_at: Time.now)
      expect(json_for(jo)).to include(state: nil)
    end

    it "is nil once somebody's used the key, or turned it off another way" do
      idle_check
      clinic_key.update!(last_called_at: 1.minute.ago)
      expect(json_for(jo)).to include(state: nil)

      clinic_key.update!(last_called_at: nil, state: "suspended")
      expect(json_for(jo)).to include(state: nil)
    end
  end

  describe "#username" do
    it "says who on your team asked" do
      expect(json_for(admin)).to include(username: admin.username)
    end

    it "isn't there for customers" do
      expect(json_for(jo)).not_to have_key(:username)
    end
  end
end
