# frozen_string_literal: true

require_relative "../support/fake_azure"

RSpec.describe DiscourseApim::KeyGuard do
  let(:azure) { FakeAzure.new }
  let(:secret) { azure.secret("free-jane") }
  let(:marker) { "[API key removed]" }

  fab!(:jane) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:helper) { Fabricate(:user, refresh_auto_groups: true) }

  before do
    # Discourse doesn't allow words this long in the titles of public topics by default
    SiteSetting.title_max_word_length = 50
    set_up_apim
    azure.add_account("jane", email: jane.email)
    sync
    DiscourseApim::Fingerprints.new.update
  end

  # What each notification they've had says, and where it goes
  def told(user)
    user
      .notifications
      .where(notification_type: DiscourseApim::NOTIFICATION_TYPE)
      .order(:id)
      .map { |notification| notification.data_hash.values_at(:kind, :path) }
  end

  def leaks
    DiscourseApim::Alert.open.where(kind: "leaked")
  end

  def everything_about(post)
    revisions = PostRevision.where(post_id: post.id).map(&:modifications)
    [post.reload.attributes, post.topic.reload.attributes, revisions, post.post_search_data].to_s
  end

  it "takes keys out of posts before they're saved, and tells whoever wrote them" do
    post = create_post(user: jane, raw: "Why does `Subscription-Key: #{secret}` not work?")

    expect(post.raw).to eq("Why does `Subscription-Key: #{marker}` not work?")
    expect(post.cooked).to include("<code>Subscription-Key: #{marker}</code>")
    expect(everything_about(post)).not_to include(secret)
    expect(told(jane)).to eq([["leaked_by_you", "/u/#{jane.username}/apim"]])
    expect(leaks.sole).to have_attributes(key: key("free-jane"), details: include("seen" => false))
  end

  it "finds them wherever they are in the text" do
    [
      "Key:#{secret}",
      "https://example.com/growth?subscription-key=#{secret}&year=2019",
      "#{secret}, or #{azure.secret("free-jane", "secondary")}",
      "my_key_#{secret}_old",
    ].each do |text|
      expect(described_class.clean(text)).to include(marker)
      expect(described_class.clean(text)).not_to match(/\h{32}/)
    end
  end

  it "finds ones that people chose for themselves" do
    chosen = %w[Northshire-Hospital-2026 c2VjcmV0LWtleQ+/c2VjcmV0LWtleQ==]
    key("free-jane").remember("primaryKey" => chosen.first, "secondaryKey" => chosen.last)

    expect(described_class.clean("#{chosen.first} and #{chosen.last}.")).to eq(
      "#{marker} and #{marker}.",
    )
  end

  it "never puts a key back, whatever admins change the wording to" do
    TranslationOverride.upsert!("en", "discourse_apim.key_removed", "[\\0 removed]")

    expect(described_class.clean("My key is #{secret}")).to eq("My key is [\\0 removed]")
  end

  it "leaves everything else alone" do
    raw = "An upload called #{SecureRandom.hex}, and some_other_very_long_name"
    expect(create_post(user: jane, raw: raw).raw).to eq(raw)
    expect(told(jane)).to be_empty

    SiteSetting.discourse_apim_remove_posted_keys = false
    expect(create_post(user: jane, raw: "It's #{secret}").raw).to eq("It's #{secret}")
  end

  it "covers titles, and private messages" do
    post =
      create_post(
        user: helper,
        title: "What is #{secret} for then",
        archetype: Archetype.private_message,
        target_usernames: jane.username,
      )

    expect(post.topic.title).to eq("What is #{marker} for then")
    expect(everything_about(post)).not_to include(secret)
    # They can't see Jane's keys, so it goes to what they wrote
    expect(told(helper)).to eq([["leaked_by_you", post.topic.relative_url]])
  end

  it "covers addresses pasted in as a title, which Discourse makes into a link" do
    address = "https://api.example.com/growth?subscription-key=#{secret}"
    post =
      create_post(user: helper, title: "#{secret} is my key", raw: address, featured_link: address)

    expect(post.topic.featured_link).to be_nil
    expect(everything_about(post)).not_to include(secret)
    expect(told(helper)).to eq([["leaked_by_you", post.topic.relative_url]])

    post.revise(helper, { featured_link: address }, force_new_version: true)
    expect(everything_about(post)).not_to include(secret)

    post.revise(helper, { featured_link: "https://example.com/docs" }, force_new_version: true)
    expect(post.topic.reload.featured_link).to eq("https://example.com/docs")
  end

  it "covers edits, and the history of what was edited" do
    post = create_post(user: jane)
    editor = Fabricate(:admin)
    post.revise(
      editor,
      { title: "Now my title has #{secret} in", raw: "And so does the post: #{secret}" },
      force_new_version: true,
    )

    expect(post.reload.raw).to eq("And so does the post: #{marker}")
    expect(post.revisions.sole.modifications["title"].last).to include(marker)
    expect(everything_about(post)).not_to include(secret)
    expect(told(editor).map(&:first)).to eq(["leaked_by_you"])
  end

  it "warns that people could have seen one that was already there" do
    post = create_post(user: helper)
    post.update_columns(raw: "Try #{secret}", cooked: "<p>Try #{secret}</p>")

    # Taking it out by hand takes it out of the history too
    post.reload.revise(Fabricate(:admin), { raw: "Try your own key" }, force_new_version: true)
    expect(everything_about(post)).not_to include(secret)
    expect(leaks).to be_empty

    post.update_columns(raw: "Try #{secret}")
    post.reload.revise(Fabricate(:admin), { raw: "Try this: #{secret}" }, force_new_version: true)
    expect(everything_about(post)).not_to include(secret)
    expect(leaks.sole.details).to include("seen" => true, "user_id" => helper.id)
    expect(leaks.sole.wording).to eq("leaked_seen")
    expect(told(helper).map(&:first)).to eq(["leaked_by_you"])
  end

  it "asks people to replace their own, if others could have seen it" do
    post = create_post(user: jane)
    post.update_columns(raw: "Mine is #{secret}")
    post.reload.revise(jane, { raw: "Mine's #{secret}, by the way" }, force_new_version: true)

    expect(told(jane)).to eq([["leaked_seen", "/u/#{jane.username}/apim"]])
  end

  it "covers posts that are waiting to be approved" do
    SiteSetting.approve_post_count = 5
    result =
      NewPostManager.new(
        jane,
        title: "What is #{secret} for then",
        raw: "I was given #{secret} and nothing works",
        archetype: Archetype.default,
      ).perform

    expect(result.action).to eq(:enqueued)
    expect(result.reviewable.reload.payload).to include(
      "title" => "What is #{marker} for then",
      "raw" => "I was given #{marker} and nothing works",
    )
    expect(told(jane).first.first).to eq("leaked_by_you")
  end

  it "covers chat" do
    SiteSetting.chat_enabled = true
    SiteSetting.chat_allowed_groups = Group::AUTO_GROUPS[:everyone]
    channel = Fabricate(:category_channel)
    channel.add(helper)
    message =
      Chat::CreateMessage.call(
        guardian: helper.guardian,
        params: {
          chat_channel_id: channel.id,
          message: "Is it #{secret}?",
        },
      ).message_instance

    expect(message.reload).to have_attributes(
      message: "Is it #{marker}?",
      cooked: "<p>Is it #{marker}?</p>",
      excerpt: "Is it #{marker}?",
    )
    expect(told(helper)).to eq([["leaked_by_you", message.url]])

    Chat::UpdateMessage.call(
      guardian: helper.guardian,
      params: {
        channel_id: channel.id,
        message_id: message.id,
        message: "It was #{secret}",
      },
    )
    expect(message.reload.message).to eq("It was #{marker}")
    expect([message.attributes, message.revisions.map(&:attributes)].to_s).not_to include(secret)
  end

  it "covers emails from people who don't have an account" do
    SiteSetting.email_in = true
    category = Fabricate(:category, email_in: "help@example.com", email_in_allow_strangers: true)
    email = <<~EMAIL
      From: Someone New <new@example.org>
      To: help@example.com
      Subject: My key isn't working any more
      Message-ID: <1@example.org>
      Date: Tue, 22 Dec 2026 10:00:00 +0000

      It's #{secret} and it worked until yesterday.
    EMAIL
    Email::Receiver.new(email).process!

    post = category.topics.last.first_post
    expect(post.raw).to eq("It's #{marker} and it worked until yesterday.")
    # They'd never see it
    expect(told(post.user)).to be_empty
    expect(leaks.sole.details).to include("user_id" => post.user_id)
  end

  describe "telling the key's owner" do
    let(:emails) { ActionMailer::Base.deliveries }

    before do
      SiteSetting.discourse_apim_alerts_enabled = true
      Jobs.run_immediately!
    end

    it "happens once a day, when someone else posts it" do
      2.times { create_post(user: helper, raw: "Try this one instead: #{secret}") }

      expect(told(helper).size).to eq(2)
      expect(told(jane)).to eq([["leaked", "/u/#{jane.username}/apim"]])
      email = emails.select { |message| message.to == [jane.email] }.sole
      expect(email.subject).to include("Your API key was posted, and we removed it")
      expect(email.text_part.decoded).to include("something #{helper.username} wrote")
      expect(email.to_s).not_to include(secret)

      freeze_time 1.day.from_now
      create_post(user: helper, raw: "It's still this one: #{secret}")
      expect(told(jane).size).to eq(2)
    end

    it "doesn't tell them twice when they posted it" do
      create_post(user: jane, raw: "My key is #{secret} if that helps")

      expect(told(jane).map(&:first)).to eq(["leaked_by_you"])
      expect(emails).to be_empty
    end

    it "tells the team too, even if we don't know whose it is" do
      team = Fabricate(:group, users: [Fabricate(:admin), helper])
      SiteSetting.discourse_apim_team_group = team.id
      SiteSetting.discourse_apim_dashboard_groups = team.id.to_s
      key("free-jane").update!(user: nil, assigned: true)
      create_post(user: helper, raw: "Whose is #{secret} please?")

      expect(told(helper).map(&:first)).to eq(["leaked_by_you"])
      expect(told(team.users.first)).to eq([["team.leaked", "/apim?key=#{key("free-jane").id}"]])
    end

    it "tells the rest of a group" do
      group = Fabricate(:group)
      [jane, helper].each { |user| group.add(user) }
      key("free-jane").update!(user: nil, group: group, assigned: true)
      create_post(user: jane, raw: "Our key is #{secret} if that helps")

      expect(told(jane).map(&:first)).to eq(["leaked_by_you"])
      expect(told(helper)).to eq([["leaked", "/g/#{group.name}/apim"]])
    end
  end

  describe "Azure's built-in key, which works for every API" do
    fab!(:member, :user)
    fab!(:team) { Fabricate(:group, users: [member]) }

    let(:secret) { azure.secret("master", "secondary") }

    before do
      SiteSetting.discourse_apim_team_group = team.id
      SiteSetting.discourse_apim_dashboard_groups = team.id.to_s
    end

    it "is taken out too, and the team is told once a day" do
      posts = 2.times.map { create_post(user: helper, raw: "Azure's test page uses #{secret}") }

      expect(posts.map(&:raw)).to all(eq("Azure's test page uses #{marker}"))
      expect(told(helper)).to eq(posts.map { |post| ["leaked_by_you", post.topic.relative_url] })
      expect(told(member)).to eq([%w[team.leaked /apim]])
      expect(member.notifications.sole.data_hash).to include("key_name" => "Azure's built-in")
      expect(leaks).to be_empty
    end

    it "needs replacing if people could have seen it" do
      post = create_post(user: helper)
      post.update_columns(raw: "Try #{secret}")
      post.reload.revise(helper, { raw: "Try this: #{secret}" }, force_new_version: true)

      expect(told(helper)).to eq([["leaked_seen", post.topic.relative_url]])
      expect(told(member)).to eq([%w[team.leaked_seen /apim]])
    end
  end
end
