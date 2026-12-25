# frozen_string_literal: true

require_relative "../support/fake_azure"

RSpec.describe DiscourseApim::CustomerSummary do
  let(:azure) { FakeAzure.new }

  fab!(:admin) { Fabricate(:admin, email: "sam@team.example") }
  fab!(:analyst) { Fabricate(:user, email: "alex@team.example") }
  fab!(:customer) { Fabricate(:user, email: "jane@clinic.example") }
  fab!(:team) { Fabricate(:group, users: [admin, analyst]) }

  before do
    set_up_apim
    SiteSetting.discourse_apim_dashboard_groups = team.id.to_s
    azure.add_account("clinic", email: "it@clinic.example")
    azure.add_account("council", email: "it@council.example")
    sync
  end

  def summary(topic)
    DiscourseApim::CustomerSummarySerializer.new(
      described_class.for_topic(admin.guardian, topic).presence,
      scope: admin.guardian,
      root: false,
    ).as_json
  end

  def references(topic)
    summary(topic)&.fetch(:keys)&.pluck(:reference)
  end

  describe ".for_topic" do
    fab!(:topic) { Fabricate(:topic, user: customer) }

    it "has the keys of whoever started it, and their groups'" do
      azure.add_account("own", email: customer.email)
      sync
      key("free-council").update!(group: Fabricate(:group, users: [customer]))

      expect(references(topic)).to contain_exactly("free-own", "free-council")
      expect(summary(topic)).to include(likely: false, others: 0, can_manage: true)
    end

    it "suggests ones nobody's been given, from where they work" do
      expect(references(topic)).to eq(["free-clinic"])
      expect(summary(topic)).to include(likely: true)

      key("free-clinic").update!(user: Fabricate(:user))
      expect(summary(topic)).to be_nil
    end

    it "doesn't suggest ones from anywhere people don't share an employer" do
      SiteSetting.discourse_apim_shared_email_domains = "clinic.example"
      expect(summary(topic)).to be_nil
    end

    it "doesn't suggest ones your team made for customers" do
      azure.add_account("colleague", email: "placeholder@team.example")
      sync

      colleague = Fabricate(:user, email: "chris@team.example")
      expect(summary(Fabricate(:topic, user: colleague))).to be_nil
    end

    it "leaves out your team, who can be in customers' groups" do
      key("free-council").update!(group: Fabricate(:group, users: [customer, analyst]))
      expect(summary(Fabricate(:topic, user: analyst))).to be_nil
    end

    it "copes with a deleted account" do
      topic.update!(user: nil)
      expect(summary(topic)).to be_nil
    end

    it "has any that need attention first, and counts the rest" do
      group = Fabricate(:group, users: [customer])
      3.times { |number| azure.add_account("more-#{number}", email: "#{number}@more.example") }
      sync
      DiscourseApim::Key.update_all(group_id: group.id)
      add_calls("free-council", [3], 40)
      add_calls("free-clinic", [3], 20)
      DiscourseApim::Alert.create!(
        key: key("free-more-2"),
        kind: "quiet",
        period: "today",
        details: {
          since: 1.day.ago,
        },
      )

      expect(references(topic)).to eq(%w[free-more-2 free-council free-clinic])
      expect(summary(topic)).to include(others: 2)
    end

    it "is about the customer when your team writes to them" do
      group = Fabricate(:group)
      key("free-council").update!(group: group)

      to_person = Fabricate(:private_message_topic, user: analyst, recipient: customer)
      expect(references(to_person)).to eq(["free-clinic"])

      to_group = Fabricate(:group_private_message_topic, user: analyst, recipient_group: group)
      expect(references(to_group)).to eq(["free-council"])
    end

    it "leaves out your team's own keys when a customer writes to them" do
      key("free-council").update!(group: team)
      message = Fabricate(:group_private_message_topic, user: customer, recipient_group: team)

      expect(references(message)).to eq(["free-clinic"])
    end
  end
end
