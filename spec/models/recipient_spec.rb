# frozen_string_literal: true

RSpec.describe DiscourseApim::Recipient do
  fab!(:jane, :user)
  fab!(:member, :user)
  fab!(:hospital) { Fabricate(:group, users: [jane, member]) }
  fab!(:clinic) { Fabricate(:group, users: [member]) }

  def choose(frequency, **recipient)
    described_class.create!(frequency:, **recipient)
  end

  describe ".everyone_for" do
    it "has each person's choice for each owner, and confirmed mailboxes" do
      choose("weekly", user: member, owner_group: hospital)
      choose("never", user: jane, owner_user: jane)
      choose("monthly", email: "team@example.org", owner_group: clinic, confirmed_at: Time.now)
      choose("monthly", email: "new@example.org", owner_group: clinic)

      found =
        described_class
          .everyone_for(jane, hospital, clinic)
          .map { |recipient| [recipient.owner, recipient.address, recipient.frequency] }

      expect(found).to contain_exactly(
        [jane, jane.email, "never"],
        [hospital, jane.email, "monthly"],
        [hospital, member.email, "weekly"],
        [clinic, member.email, "monthly"],
        [clinic, "team@example.org", "monthly"],
      )
    end

    it "takes no more queries for more owners" do
      few = track_sql_queries { described_class.everyone_for(clinic).each(&:address) }.size
      many = track_sql_queries { described_class.everyone_for(jane, hospital, clinic) }.size

      expect(many).to be <= few + 1
    end
  end
end
