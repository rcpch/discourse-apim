# frozen_string_literal: true

require_relative "../support/fake_azure"

RSpec.describe DiscourseApim::OwnerNotice do
  fab!(:admin)

  let(:azure) { FakeAzure.new }
  let(:clinic_key) { key("free-clinic") }

  before do
    freeze_time Time.utc(2026, 12, 25, 14, 30)
    set_up_apim
    azure.add_account("clinic", email: "it@clinic.example")
    sync
  end

  def add_notice(kind, **details)
    clinic_key.notices.create!(kind:, reason: "Because", user: admin, **details)
  end

  describe ".resolve_finished" do
    def resolve_finished
      described_class.resolve_finished
    end

    it "forgets why a key was turned off once somebody's turned it back on in Azure" do
      notice = add_notice("suspended")
      clinic_key.update!(state: "suspended")
      expect { resolve_finished }.not_to change { notice.reload.resolved_at }

      clinic_key.update!(state: "active")
      expect { resolve_finished }.to change { notice.reload.resolved_at }.from(nil)
    end

    it "stops telling people to use their new key once a call has worked" do
      notice = add_notice("replaced")
      hour = Time.now.utc.beginning_of_hour

      # This could have been before it was replaced
      add_usage(clinic_key, hour, hourly: true, success: 5)
      add_usage(clinic_key, hour.beginning_of_day, hourly: false, success: 5)
      add_usage(clinic_key, hour + 1.hour, hourly: true, other: 3)
      expect { resolve_finished }.not_to change { notice.reload.resolved_at }

      add_usage(clinic_key, hour + 2.hours, hourly: true, success: 1)
      expect { resolve_finished }.to change { notice.reload.resolved_at }.from(nil)
    end

    it "carries on asking for a key to be replaced, however much it's used" do
      notice = add_notice("replacement_due", due_on: 1.week.from_now)
      add_usage(clinic_key, 1.hour.from_now.beginning_of_hour, hourly: true, success: 5)

      expect { resolve_finished }.not_to change { notice.reload.resolved_at }
    end
  end

  describe "#overdue?" do
    it "gives them until the end of the day" do
      notice = add_notice("replacement_due", due_on: Date.new(2026, 12, 25))
      expect(notice).not_to be_overdue

      freeze_time Time.utc(2026, 12, 26, 0, 5)
      expect(notice).to be_overdue
    end

    it "is never true of one without a date" do
      expect(add_notice("suspended")).not_to be_overdue
    end
  end
end
