# frozen_string_literal: true

require_relative "../support/fake_azure"

RSpec.describe "Choosing reports" do
  let(:azure) { FakeAzure.new }

  fab!(:jane) { Fabricate(:user, email: "jane@example.com") }
  fab!(:group)
  fab!(:member) { Fabricate(:user).tap { |user| group.add(user) } }

  before do
    set_up_apim
    SiteSetting.discourse_apim_reports_enabled = true
    SiteSetting.discourse_apim_alerts_enabled = true
  end

  def recipient(user, owner)
    DiscourseApim::Recipient.for_user(user, owner)
  end

  it "is up to each person" do
    sign_in(jane)
    put "/apim/reports.json", params: { username: jane.username, frequency: "weekly" }
    expect(response.parsed_body["frequency"]).to eq("weekly")
    expect(recipient(jane, jane).frequency).to eq("weekly")

    put "/apim/reports.json", params: { username: jane.username, frequency: "hourly" }
    expect(response.status).to eq(422)

    put "/apim/reports.json", params: { username: member.username, frequency: "weekly" }
    expect(response.status).to eq(404)

    sign_in(Fabricate(:admin))
    put "/apim/reports.json", params: { username: jane.username, frequency: "never" }
    expect(response.status).to eq(403)
  end

  it "only offers what the site sends" do
    sign_in(jane)
    reports = -> do
      get "/apim/keys.json", params: { username: jane.username }
      response.parsed_body["reports"]
    end

    expect(reports.call).to include(
      "choices" => %w[weekly monthly attention never],
      "frequency" => "monthly",
    )

    SiteSetting.discourse_apim_reports_enabled = false
    expect(reports.call).to include("choices" => %w[attention never], "frequency" => "attention")

    SiteSetting.discourse_apim_alerts_enabled = false
    expect(reports.call).to be_nil
  end

  it "can be daily for a launch, then goes back to normal by itself" do
    sign_in(member)
    put "/apim/reports.json", params: { group_name: group.name, go_live: true }

    expect(recipient(member, group).report_frequency).to eq("daily")
    freeze_time 15.days.from_now
    expect(recipient(member, group).report_frequency).to eq("monthly")
  end

  it "defaults to never for people who've turned off all email" do
    never = UserOption.email_level_types[:never]
    jane.user_option.update!(email_level: never, email_messages_level: never)

    expect(recipient(jane, jane).frequency).to eq("never")
  end

  describe "shared mailboxes" do
    let(:mailbox) { DiscourseApim::Recipient.mailboxes.sole }

    before do
      Jobs.run_immediately!
      ActionMailer::Base.deliveries.clear
      sign_in(member)
      post "/apim/reports/mailboxes.json",
           params: {
             group_name: group.name,
             email: "Team@example.org",
           }
    end

    it "need confirming from the mailbox, by more than opening the link" do
      expect(ActionMailer::Base.deliveries.sole.to).to eq(["team@example.org"])
      expect(DiscourseApim::Recipient.everyone_for(group).map(&:address)).to eq([member.email])

      sign_out
      get "/apim/preferences/#{mailbox.token}"
      expect(response.status).to eq(200)
      expect(mailbox.reload.confirmed_at).to be_nil

      post "/apim/preferences/#{mailbox.token}", params: { frequency: "weekly" }
      expect(mailbox.reload).to have_attributes(frequency: "weekly", confirmed_at: be_present)
      expect(DiscourseApim::Recipient.everyone_for(group).map(&:address)).to include(
        "team@example.org",
      )
    end

    it "can be removed, but not by outsiders" do
      sign_in(jane)
      delete "/apim/reports/mailboxes/#{mailbox.id}.json", params: { group_name: group.name }
      expect(response.status).to eq(404)

      sign_in(member)
      delete "/apim/reports/mailboxes/#{mailbox.id}.json", params: { group_name: group.name }
      expect(DiscourseApim::Recipient.mailboxes).to be_empty
    end

    it "must be real addresses, and not too many" do
      post "/apim/reports/mailboxes.json", params: { group_name: group.name, email: "nonsense" }
      expect(response.status).to eq(422)

      5.times do |i|
        post "/apim/reports/mailboxes.json",
             params: {
               group_name: group.name,
               email: "m#{i}@example.org",
             }
      end
      expect(response.status).to eq(422)
      expect(DiscourseApim::Recipient.mailboxes.count).to eq(5)
    end
  end

  describe "from an email, without logging in" do
    let(:row) { recipient(jane, jane).tap(&:save!) }

    it "changes nothing until the form is sent" do
      get "/apim/preferences/#{row.token}", params: { frequency: "never" }
      expect(response.body).to include("jane@example.com")
      expect(row.reload.frequency).to eq("monthly")

      post "/apim/preferences/#{row.token}", params: { frequency: "never" }
      expect(row.reload.frequency).to eq("never")
    end

    it "supports one-click unsubscribe" do
      post "/apim/preferences/#{row.token}", params: { "List-Unsubscribe" => "One-Click" }
      expect(row.reload.frequency).to eq("never")
    end

    it "works for the team's summary, while they can see the dashboard" do
      team = Fabricate(:group, users: [member])
      SiteSetting.discourse_apim_dashboard_groups = team.id.to_s
      summary = DiscourseApim::Recipient.for_team(member).tap(&:save!)

      get "/apim/preferences/#{summary.token}"
      expect(response.body).to include("every customer", 'value="monthly"')
      expect(response.body).not_to include('value="attention"')
      post "/apim/preferences/#{summary.token}", params: { frequency: "weekly" }
      expect(summary.reload.frequency).to eq("weekly")

      expect(summary.entitled?).to eq(true)
      team.remove(member)
      expect(DiscourseApim::Recipient.find(summary.id).entitled?).to eq(false)
    end

    it "needs a valid link" do
      get "/apim/preferences/nonsense"
      expect(response.status).to eq(404)
    end

    it "works on a site where everything else needs a login" do
      SiteSetting.login_required = true
      get "/apim/preferences/#{row.token}"
      expect(response.status).to eq(200)
    end
  end
end
