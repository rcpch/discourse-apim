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
