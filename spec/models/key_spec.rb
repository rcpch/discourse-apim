# frozen_string_literal: true

require_relative "../support/fake_azure"

RSpec.describe DiscourseApim::Key do
  fab!(:admin)
  fab!(:invite) { Fabricate(:invite, email: "jo@clinic.example", invited_by: admin) }

  let(:azure) { FakeAzure.new }
  let(:clinic_key) { key("free-clinic") }

  before do
    set_up_apim
    azure.add_account("clinic", email: "it@clinic.example")
    sync
    clinic_key.update!(invited_email: invite.email, invited_by: admin, invited_at: 1.day.ago)
  end

  describe ".waiting_for_owner" do
    it "has a key until its invitation runs out" do
      freeze_time 1.second.before(invite.expires_at)
      expect(described_class.waiting_for_owner).to contain_exactly(clinic_key)

      freeze_time 2.seconds.from_now
      expect(described_class.waiting_for_owner).to be_empty
    end

    it "doesn't have a key once its invitation has been withdrawn" do
      invite.trash!

      expect(described_class.waiting_for_owner).to be_empty
    end
  end

  describe "#could_move_to" do
    let(:free_plan) { DiscourseApim::Plan.find_by(azure_id: "free") }
    let(:paid_plan) { DiscourseApim::Plan.find_by(azure_id: "paid") }

    it "has the other plans with every API it can use" do
      expect(clinic_key.could_move_to([free_plan, paid_plan])).to contain_exactly(paid_plan)

      free_plan.update!(api_ids: %w[growth places])
      expect(clinic_key.reload.could_move_to([paid_plan])).to be_empty
    end
  end

  describe "#notice" do
    def add_notice(kind, **details)
      clinic_key.notices.create!(kind:, reason: "Because", user: admin, **details)
    end

    it "is nil if there's nothing to say" do
      add_notice("suspended", resolved_at: Time.now)

      expect(clinic_key.notice).to be_nil
    end

    it "is the latest one while it's working" do
      add_notice("replaced")
      due = add_notice("replacement_due", due_on: 1.week.from_now)

      expect(clinic_key.notice).to eq(due)
    end

    it "is only ever why it was turned off if it doesn't work" do
      add_notice("replacement_due", due_on: 1.week.from_now)
      clinic_key.update!(state: "suspended")
      expect(clinic_key.reload.notice).to be_nil

      suspended = add_notice("suspended")
      expect(clinic_key.reload.notice).to eq(suspended)
    end
  end

  describe "#describe_last_call" do
    before do
      freeze_time Time.utc(2026, 12, 25)
      PluginStore.set("discourse-apim", "known_from", Time.utc(2026, 3, 1).iso8601)
    end

    it "says when it was last used" do
      clinic_key.last_called_at = Time.utc(2026, 5, 4)

      expect(clinic_key.describe_last_call).to eq("The last call was on 4 May.")
    end

    it "says when it was made if it's never been used" do
      clinic_key.azure_created_at = Time.utc(2026, 4, 2)

      expect(clinic_key.describe_last_call).to eq(
        "There haven't been any calls since it was made, on 2 April.",
      )
    end

    it "doesn't say never if it's older than Azure's figures" do
      clinic_key.azure_created_at = Time.utc(2025, 4, 2)

      expect(clinic_key.describe_last_call).to eq("There haven't been any calls since 1 March.")
    end
  end

  describe "#resolve_leaks" do
    before do
      details = { fingerprint: "posted", seen: true, at: Time.now.iso8601 }
      DiscourseApim::Alert.raise_once(clinic_key, "leaked", "today", details)
    end

    it "stops warning about a key that's been replaced" do
      clinic_key.update!(fingerprints: %w[new spare])

      expect { clinic_key.resolve_leaks }.to change { DiscourseApim::Alert.open.count }.to(0)
    end

    it "carries on if it's still one of theirs" do
      clinic_key.update!(fingerprints: %w[new posted])

      expect { clinic_key.resolve_leaks }.not_to change { DiscourseApim::Alert.open.count }
    end

    it "carries on if we haven't read the ones they have now" do
      clinic_key.update!(fingerprints: [])

      expect { clinic_key.resolve_leaks }.not_to change { DiscourseApim::Alert.open.count }
    end
  end

  describe "#save" do
    it "forgets who was invited when the key gets a different owner" do
      clinic_key.update!(group: Fabricate(:group))

      expect(clinic_key.reload).to have_attributes(
        invited_email: nil,
        invited_by: nil,
        invited_at: nil,
      )
    end

    it "forgets who was invited when the owner is taken away" do
      clinic_key.update_columns(user_id: admin.id)
      clinic_key.update!(user: nil)

      expect(clinic_key.reload).to have_attributes(
        invited_email: nil,
        invited_by: nil,
        invited_at: nil,
      )
    end

    it "remembers who was invited when anything else changes" do
      expect { clinic_key.update!(organisation: "Northshire Clinic") }.not_to change {
        clinic_key.reload.slice(:invited_email, :invited_by_id, :invited_at)
      }
    end
  end
end
