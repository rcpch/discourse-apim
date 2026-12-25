# frozen_string_literal: true

require_relative "../support/fake_azure"

RSpec.describe DiscourseApim::NoteSerializer do
  fab!(:admin)
  fab!(:author, :moderator)
  fab!(:colleague, :moderator)
  fab!(:topic) { Fabricate(:private_message_topic, user: author) }

  let(:azure) { FakeAzure.new }
  let(:message) { DiscourseApim::Note.new(user: author, topic:, text: topic.title) }
  let(:written_note) { DiscourseApim::Note.new(user: author, text: "Rang them") }

  before do
    set_up_apim
    SiteSetting.discourse_apim_dashboard_groups = Group::AUTO_GROUPS[:moderators].to_s
  end

  def json_for(note, viewer)
    described_class.new(note, scope: viewer.guardian, root: false).as_json
  end

  describe "#path" do
    it "is where the message is, for whoever sent it and admins" do
      [author, admin].each do |viewer|
        expect(json_for(message, viewer)).to include(path: "/t/#{topic.id}")
      end
    end

    it "isn't there for anyone else, as they can't read the message" do
      expect(json_for(message, colleague)).not_to have_key(:path)
    end

    it "isn't there for a note that someone's written" do
      expect(json_for(written_note, admin)).not_to have_key(:path)
    end
  end

  describe "#can_remove" do
    it "is false for a message, even for whoever sent it and admins" do
      [author, admin].each do |viewer|
        expect(json_for(message, viewer)).to include(can_remove: false)
      end
    end

    it "is true for whoever wrote a note, and people who can change the dashboard" do
      { author => true, admin => true, colleague => false }.each do |viewer, can_remove|
        expect(json_for(written_note, viewer)).to include(can_remove:)
      end
    end
  end
end
