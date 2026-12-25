# frozen_string_literal: true

require_relative "../support/fake_azure"

RSpec.describe DiscourseApim::IdleCheck do
  fab!(:admin)

  let(:azure) { FakeAzure.new }
  let(:clinic_key) { key("free-clinic") }
  let(:due_on) { Date.new(2027, 1, 22) }
  let(:idle_check) { ask_if_needed(clinic_key, by: admin, due_on:) }

  before do
    freeze_time Time.utc(2026, 12, 25, 14, 30)
    set_up_apim
    azure.add_account("clinic", email: "it@clinic.example")
    sync
    idle_check
  end

  def turn_off(**details)
    clinic_key.update!(state: "suspended")
    notice = clinic_key.notices.suspended.create!(reason: "Nobody's using it", user: admin)
    idle_check.resolve("unanswered", notice:, **details)
    notice
  end

  describe ".to_answer" do
    before { idle_check.resolve("kept") }

    it "is the latest one about a key" do
      latest = ask_if_needed(clinic_key, by: admin)

      expect(described_class.to_answer(clinic_key.id, nil)).to eq(latest)
    end

    it "is the one they were emailed about if they've used a link" do
      ask_if_needed(clinic_key, by: admin)

      expect(described_class.to_answer(clinic_key.id, idle_check.token)).to eq(idle_check)
    end

    it "is nil if the link was about another key" do
      expect(described_class.to_answer(clinic_key.id + 1, idle_check.token)).to be_nil
    end
  end

  describe ".resolve_finished" do
    def resolve_finished
      described_class.resolve_finished
    end

    it "leaves ones that are still waiting for an answer" do
      clinic_key.update!(last_called_at: 91.days.ago)

      expect { resolve_finished }.not_to change { idle_check.reload.attributes }
    end

    it "notices when somebody's used the key since" do
      clinic_key.update!(last_called_at: 1.hour.ago)
      resolve_finished

      expect(idle_check.reload).to have_attributes(outcome: "used", resolved_at: eq_time(Time.now))
    end

    it "closes ones for keys that have been turned off some other way" do
      clinic_key.update!(state: "cancelled")
      resolve_finished

      expect(idle_check.reload).to be_closed
    end

    it "doesn't change ones that have been answered" do
      idle_check.resolve("kept")
      clinic_key.update!(last_called_at: 1.hour.ago)

      expect { resolve_finished }.not_to change { idle_check.reload.outcome }
    end
  end

  describe "#waiting?" do
    it "is true until they've answered" do
      expect(idle_check).to be_waiting

      idle_check.resolve("kept")
      expect(idle_check).not_to be_waiting
    end

    it "is false as soon as we hear that somebody's used the key" do
      clinic_key.update!(last_called_at: 1.minute.ago)

      expect(idle_check.reload).not_to be_waiting
    end

    it "is false if the key doesn't work any more" do
      clinic_key.update!(state: "suspended")

      expect(idle_check.reload).not_to be_waiting
    end
  end

  describe "#overdue?" do
    let(:due_on) { Date.new(2026, 12, 25) }

    it "gives them until the end of the day" do
      expect(idle_check).not_to be_overdue

      freeze_time Time.utc(2026, 12, 26, 0, 5)
      expect(idle_check).to be_overdue
    end

    it "is false once they've answered" do
      idle_check.resolve("kept")
      freeze_time 1.week.from_now

      expect(idle_check).not_to be_overdue
    end
  end

  describe "#turned_off?" do
    it "is true if that's why the key doesn't work" do
      expect(idle_check).not_to be_turned_off

      turn_off
      expect(idle_check.reload).to be_turned_off
    end

    it "is false once somebody's turned it back on" do
      turn_off.update!(resolved_at: Time.now)
      clinic_key.update!(state: "active")

      expect(idle_check.reload).not_to be_turned_off
    end

    it "is false if somebody's turned it off for another reason since" do
      turn_off.update!(resolved_at: Time.now)
      clinic_key.notices.suspended.create!(reason: "Unpaid", user: admin)

      expect(idle_check.reload).not_to be_turned_off
    end
  end

  describe "#recent?" do
    it "is true while it's waiting for an answer, however long that takes" do
      freeze_time 2.years.from_now

      expect(idle_check).to be_recent
    end

    it "is true for a year if they still need the key" do
      idle_check.resolve("kept")
      freeze_time 364.days.from_now
      expect(idle_check).to be_recent

      freeze_time 2.days.from_now
      expect(idle_check).not_to be_recent
    end

    it "is false if they used the key instead of answering" do
      idle_check.resolve("used")

      expect(idle_check).not_to be_recent
    end
  end
end
