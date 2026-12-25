# frozen_string_literal: true

require_relative "../support/fake_azure"

RSpec.describe DiscourseApim::DashboardController do
  let(:azure) { FakeAzure.new }

  fab!(:admin)
  fab!(:staff, :user)
  fab!(:staff_group) { Fabricate(:group).tap { |group| group.add(staff) } }
  fab!(:outsider, :user)

  before do
    set_up_apim
    SiteSetting.discourse_apim_dashboard_groups = staff_group.id.to_s
    azure.add_account("customer", email: "customer@example.org")
    azure.record("free-customer", 1.hour.ago, success: 90, other: 10)
    sync
  end

  let(:key_id) { key("free-customer").id }

  describe "#index" do
    before { sign_in(staff) }

    def apis
      get "/apim/dashboard.json"
      response.parsed_body["apis"].index_by { |api| api["id"] }
    end

    it "says which keys can call each API, leaving out ones that nobody can" do
      azure.add_api("tides", path: "tides/v1")
      azure.add_api("internal", path: "internal/v1")
      DiscourseApim::Sync.new.catalogue
      azure.add_account("council", email: "it@council.example", scope: "/apis/tides")
      sync
      free = DiscourseApim::Plan.find_by!(azure_id: "free")

      expect(apis).to match(
        "growth" => include("name" => "Growth API", "plan_ids" => [free.id], "key_ids" => []),
        "tides" => include("plan_ids" => [], "key_ids" => [key("free-council").id]),
      )
    end

    it "says who could be invited to have a key, until somebody has been" do
      invite_email = -> do
        get "/apim/dashboard.json"
        response.parsed_body["keys"].sole["invite_email"]
      end
      expect(invite_email.call).to eq("customer@example.org")

      key("free-customer").wait_for(Fabricate(:invite).email, invited_by: admin)
      expect(invite_email.call).to be_nil
    end

    it "has a message to start from, for people who can invite lots of customers at once" do
      get "/apim/dashboard.json"
      expect(response.parsed_body["bulk_invitation"]).to be_nil

      sign_in(admin)
      get "/apim/dashboard.json"
      expect(response.parsed_body["bulk_invitation"]).to eq(
        "message" => I18n.t("discourse_apim.bulk_invitation"),
      )

      SiteSetting.allow_bulk_invite = false
      get "/apim/dashboard.json"
      expect(response.parsed_body["bulk_invitation"]).to be_nil
    end

    it "says who could be asked if they still need a key, to people who can ask" do
      unused = -> do
        get "/apim/dashboard.json"
        response.parsed_body["keys"].find { |row| row["id"] == key("free-ward").id }["unused"]
      end
      azure.add_account("ward", email: "it@ward.example", created: 100.days.ago.iso8601)
      sync
      expect(unused.call).to be_nil

      sign_in(admin)
      expect(unused.call).to include("contact" => "it@ward.example")

      key("free-ward").update!(azure_user_email: nil)
      expect(unused.call).to include("contact" => nil)
      ask_if_needed(key("free-ward"), by: admin)
      expect(unused.call).to be_nil
    end

    it "says what came of the last time they were asked" do
      last_asked = -> do
        get "/apim/dashboard.json"
        response.parsed_body["keys"].sole["idle_check"]
      end
      key("free-customer").update!(last_called_at: 100.days.ago)
      expect(last_asked.call).to be_nil

      ask_if_needed(key("free-customer"), by: admin).resolve("kept")
      expect(last_asked.call).to include("state" => "kept", "username" => admin.username)

      ask_if_needed(key("free-customer"), by: admin)
      expect(last_asked.call).to include("state" => "waiting")
    end

    it "counts keys for every API" do
      azure.add_account("council", email: "it@council.example", scope: "/apis")
      sync

      expect(apis["growth"]["key_ids"]).to eq([key("free-council").id])
    end

    it "is for the chosen groups and admins only" do
      [staff, admin].each do |user|
        sign_in(user)
        get "/apim/dashboard.json"
        expect(response.status).to eq(200)
      end

      sign_in(outsider)
      %w[/apim /apim/dashboard.json /apim/dashboard/customers.csv].each do |path|
        get path
        expect(response.status).to eq(404)
      end
      post "/apim/dashboard/refresh.json"
      expect(response.status).to eq(404)
    end

    it "shows totals and every key" do
      sign_in(staff)
      get "/apim/dashboard.json"

      body = response.parsed_body
      expect(body["totals"]).to include(
        "day_calls" => 100,
        "calls" => 100,
        "rejected" => 10,
        "active_keys" => 1,
      )
      expect(body["keys"].sole).to include(
        "name" => "Free",
        "owner" => nil,
        "status" => "working",
        "calls" => 100,
      )
      %w[primary secondary].each do |slot|
        expect(response.body).not_to include(azure.secret("free-customer", slot))
      end
    end

    it "says when a key has been posted, until it's replaced" do
      leaked = -> do
        get "/apim/dashboard.json"
        response.parsed_body["keys"].sole["leaked"]
      end
      apim_key = key("free-customer")
      apim_key.remember(azure.show_api_keys(sid: "free-customer"))
      sign_in(staff)
      expect(leaked.call).to be_nil

      create_post(user: admin, raw: "Is this theirs? #{azure.secret("free-customer")}")
      expect(leaked.call).to include("seen" => false)

      apim_key.reload.finish_replacing
      expect(leaked.call).to be_nil
    end

    it "says which keys only your team can see" do
      group = Fabricate(:group, users: [admin])
      only_team = -> do
        get "/apim/dashboard.json"
        response.parsed_body["keys"].sole.dig("owner", "only_team")
      end
      sign_in(admin)

      [staff, staff_group, group].each do |owner|
        put "/apim/dashboard/keys/#{key_id}.json",
            params: {
              owner: owner.try(:username) || owner.name,
            }
        expect(only_team.call).to eq(true)
      end

      group.add(outsider)
      expect(only_team.call).to eq(false)

      put "/apim/dashboard/keys/#{key_id}.json", params: { owner: outsider.username }
      expect(only_team.call).to eq(false)
    end

    it "says when Azure can't be reached, keeping the last figures" do
      Jobs.run_immediately!
      azure.stubs(:list_users).raises(
        DiscourseApim::AzureApim::Error.new("Forbidden", "AuthorizationFailed"),
      )
      sign_in(staff)
      messages =
        MessageBus.track_publish(DiscourseApim::Dashboard::CHANNEL) do
          post "/apim/dashboard/refresh.json"
        end
      expect(messages.size).to eq(1)

      get "/apim/dashboard.json"
      expect(response.parsed_body).to include("error" => "Forbidden")
      expect(response.parsed_body["keys"].size).to eq(1)
    end

    it "tells admins why it can't read the logs, if it's managing without them" do
      DiscourseApim::Sync.start_afresh
      hide_logs("Give it a role")
      sync

      { admin => "Give it a role", staff => nil }.each do |user, problem|
        sign_in(user)
        get "/apim/dashboard.json"
        expect(response.parsed_body).to include("logs_problem" => problem, "error" => nil)
        expect(response.parsed_body["totals"]).to include("calls" => 100, "rejected" => 10)
      end
    end

    it "leaves figures blank when they aren't known, rather than showing none" do
      azure.first_logged_call = 2.hours.ago
      DiscourseApim::Sync.start_afresh
      sync
      sign_in(staff)
      get "/apim/dashboard.json"

      expect(response.parsed_body["totals"]).to include(
        "day_calls" => nil,
        "previous_calls" => nil,
        "calls" => 100,
      )
      expect(response.parsed_body["keys"].sole).to include(
        "known_from" => 2.hours.ago.utc.to_date.iso8601,
        "previous_calls" => nil,
      )
    end
  end

  describe "#export" do
    before do
      azure.add_account("council", email: "it@council.example")
      azure.record("free-council", 1.hour.ago, success: 200)
      sync
      sign_in(staff)
    end

    def exported(column = "Calls, last 30 days")
      rows = CSV.parse(response.body.delete_prefix("\uFEFF"), headers: true)
      rows.map { |row| row[column] }
    end

    it "has every customer, with the most calls first" do
      get "/apim/dashboard/customers.csv"

      expect(response.status).to eq(200)
      expect(exported).to eq(%w[200 100])
    end

    it "goes by name for customers with the same number of calls" do
      %w[Ward Annexe].each do |name|
        azure.add_account(name, email: "it@#{name}.example")
        azure.subscriptions["free-#{name}"]["properties"]["displayName"] = name
      end
      sync
      get "/apim/dashboard/customers.csv"

      expect(exported("Customer").last(2)).to eq(%w[Annexe Ward])
    end

    it "has what your team called a key in Azure, once somebody else has it" do
      key("free-customer").update!(
        user: Fabricate(:user, name: "Jane Smith"),
        azure_user_email: admin.email,
        display_name: "Northshire Hospital",
      )

      get "/apim/dashboard/customers.csv", params: { ids: key_id }

      expect(CSV.parse(response.body.delete_prefix("\uFEFF"), headers: true).sole.to_h).to include(
        "Customer" => "Jane Smith",
        "Organisation" => "Northshire Hospital",
      )
    end

    it "only has the keys it's given, if there are some" do
      get "/apim/dashboard/customers.csv", params: { ids: "#{key_id},0,nonsense" }

      expect(response.status).to eq(200)
      expect(exported).to eq(%w[100])
    end

    it "exports customers without letting names run as formulas" do
      azure.users["customer"]["properties"]["email"] = "=cmd@example.org"
      sync
      sign_in(staff)
      get "/apim/dashboard/customers.csv"

      expect(response.body).to include("'=cmd@example.org")
    end
  end

  describe "#refresh" do
    it "updates in the background, then tells open dashboards" do
      Jobs.run_immediately!
      azure.record("free-customer", 1.minute.ago, success: 5)
      sign_in(staff)

      message =
        MessageBus
          .track_publish(DiscourseApim::Dashboard::CHANNEL) { post "/apim/dashboard/refresh.json" }
          .sole
      expect(response.status).to eq(204)
      expect(message.group_ids).to contain_exactly(Group::AUTO_GROUPS[:admins], staff_group.id)

      get "/apim/dashboard.json"
      expect(response.parsed_body["totals"]).to include("calls" => 105)
    end
  end

  describe "#update_key" do
    it "lets only admins choose who owns a key" do
      sign_in(staff)
      put "/apim/dashboard/keys/#{key_id}.json", params: { owner: staff.username }
      expect(response.status).to eq(403)

      sign_in(admin)
      put "/apim/dashboard/keys/#{key_id}.json", params: { owner: staff_group.name }
      expect(response.parsed_body["owner"]).to include(
        "name" => staff_group.name,
        "is_group" => true,
      )

      # and the choice survives the next update
      sync
      expect(key("free-customer").group).to eq(staff_group)

      put "/apim/dashboard/keys/#{key_id}.json", params: { owner: "" }
      expect(key("free-customer").reload.owner).to be_nil
    end

    it "doesn't treat saving a guide as choosing the owner" do
      owner = Fabricate(:user, email: "customer@example.org")
      sync
      sign_in(admin)
      put "/apim/dashboard/keys/#{key_id}.json",
          params: {
            owner: owner.username,
            guide_calls_per_month: 300,
          }

      expect(key("free-customer")).to have_attributes(
        user: owner,
        assigned: false,
        guide_calls_per_month: 300,
      )
      expect(UserHistory.where(custom_type: "apim_key_assigned")).to be_empty
      expect(UserHistory.where(custom_type: "apim_guide_changed").count).to eq(1)
    end

    it "saves nothing if part of it is wrong" do
      sign_in(admin)
      put "/apim/dashboard/keys/#{key_id}.json",
          params: {
            owner: staff.username,
            guide_calls_per_month: 0,
          }

      expect(response.status).to eq(422)
      expect(key("free-customer").owner).to be_nil
    end

    it "does not give a key to an automatic group" do
      sign_in(admin)
      put "/apim/dashboard/keys/#{key_id}.json", params: { owner: "trust_level_0" }

      expect(response.status).to eq(422)
      expect(key("free-customer").owner).to be_nil
    end

    it "lets admins set a guide for one customer, which wins over their plan's" do
      DiscourseApim::Plan.find_by!(azure_id: "free").update!(
        quota_calls: nil,
        guide_calls_per_month: 50,
      )
      sign_in(staff)
      put "/apim/dashboard/keys/#{key_id}.json", params: { guide_calls_per_month: 80 }
      expect(response.status).to eq(403)

      sign_in(admin)
      get "/apim/dashboard.json"
      expect(response.parsed_body["keys"].sole).to include(
        "status" => "over_guide",
        "needs_attention" => false,
      )

      put "/apim/dashboard/keys/#{key_id}.json", params: { guide_calls_per_month: 5000 }
      expect(response.parsed_body).to include("status" => "working")
      expect(response.parsed_body["allowance"]).to include("limit" => 5000, "enforced" => false)
      expect(response.parsed_body["owner"]).to be_nil

      sync
      expect(key("free-customer").guide_calls_per_month).to eq(5000)
    end

    it "remembers who to write to, and what your team knows about a customer" do
      sign_in(admin)
      details = {
        contact: " accounts@customer.example ",
        organisation: "Customer Ltd",
        purpose: "Charts\nfor schools",
        arrangement: "paying",
      }
      put "/apim/dashboard/keys/#{key_id}.json", params: details
      expect(response.parsed_body).to include(
        "contact" => "accounts@customer.example",
        "organisation" => "Customer Ltd",
        "purpose" => "Charts\nfor schools",
      )

      get "/apim/dashboard/customers.csv"
      expect(CSV.parse(response.body.delete_prefix("\uFEFF"), headers: true).sole.to_h).to include(
        "Organisation" => "Customer Ltd",
        "Contact email" => "accounts@customer.example",
        "Used for" => "Charts\nfor schools",
        "Agreed" => "Paying",
      )

      # and an update from Azure doesn't touch it
      sync
      put "/apim/dashboard/keys/#{key_id}.json", params: { contact: "", arrangement: "" }
      expect(key("free-customer")).to have_attributes(
        organisation: "Customer Ltd",
        contact: nil,
        arrangement: nil,
        agreed: "free",
      )

      [{ contact: "nonsense" }, { arrangement: "maybe" }, { organisation: "a" * 201 }].each do |bad|
        put "/apim/dashboard/keys/#{key_id}.json", params: bad
        expect(response.status).to eq(422)
      end
    end

    context "when someone's been invited to have a key" do
      let(:jo) { "jo@clinic.example" }

      before do
        sign_in(admin)
        post "/apim/dashboard/keys/#{key_id}/invite.json", params: { email: jo }
      end

      it "withdraws their invitation if you choose somebody else" do
        put "/apim/dashboard/keys/#{key_id}.json", params: { owner: outsider.username }

        expect(response.parsed_body).to include("invited" => nil)
        expect(Invite.exists?(email: jo)).to eq(false)
      end

      it "leaves it alone if you change anything else, or it can't be saved" do
        put "/apim/dashboard/keys/#{key_id}.json", params: { owner: "", purpose: "Growth charts" }
        expect(response.status).to eq(200)

        put "/apim/dashboard/keys/#{key_id}.json",
            params: {
              owner: outsider.username,
              guide_calls_per_month: 0,
            }
        expect(response.status).to eq(422)

        expect(key("free-customer").invited_email).to eq(jo)
        expect(Invite.exists?(email: jo)).to eq(true)
      end
    end

    context "when they manage it without being an admin" do
      fab!(:manager, :user)
      fab!(:managers) { Fabricate(:group, users: [manager]) }

      before do
        SiteSetting.discourse_apim_manager_groups = managers.id.to_s
        sign_in(manager)
      end

      let(:plan) { DiscourseApim::Plan.find_by!(azure_id: "paid") }

      it "can change everything on it, but only if they can see it" do
        put "/apim/dashboard/keys/#{key_id}.json", params: { arrangement: "paying" }
        expect(response.status).to eq(404)

        staff_group.add(manager)
        put "/apim/dashboard/keys/#{key_id}.json",
            params: {
              owner: staff_group.name,
              arrangement: "paying",
            }
        expect(response.parsed_body).to include("arrangement" => "paying", "plan_agreed" => "free")
        put "/apim/dashboard/plans/#{plan.id}.json", params: { hidden: true, arrangement: "paying" }
        expect(plan.reload).to have_attributes(hidden: true, arrangement: "paying")

        get "/apim/dashboard.json"
        expect(response.parsed_body).to include(
          "can_manage" => true,
          "can_change_settings" => false,
        )
        expect(UserHistory.where(acting_user_id: manager.id).pluck(:custom_type)).to eq(
          %w[apim_key_assigned apim_arrangement_changed apim_plan_changed],
        )
      end

      it "still can't do what's only for admins" do
        staff_group.add(manager)
        post "/apim/keys.json", params: { group_name: staff_group.name, plan_id: "paid" }
        expect(response.status).to eq(404)
        put "/apim/apis.json", params: { api: "growth" }
        expect(response.status).to eq(403)
      end
    end
  end

  describe "#update_plan" do
    it "lets admins set a guide limit" do
      plan = DiscourseApim::Plan.find_by!(azure_id: "paid")
      sign_in(staff)
      put "/apim/dashboard/plans/#{plan.id}.json", params: { guide_calls_per_month: 2000 }
      expect(response.status).to eq(403)

      sign_in(admin)
      put "/apim/dashboard/plans/#{plan.id}.json", params: { guide_calls_per_month: 2000 }
      expect(plan.reload.guide_calls_per_month).to eq(2000)

      put "/apim/dashboard/plans/#{plan.id}.json", params: { guide_calls_per_month: -1 }
      expect(response.status).to eq(422)

      DiscourseApim::Sync.new.catalogue
      expect(plan.reload.guide_calls_per_month).to eq(2000)
    end

    it "lets admins choose which plans customers can ask for" do
      plan = DiscourseApim::Plan.find_by!(azure_id: "paid")
      expect(plan.requestable).to eq(false)

      sign_in(admin)
      put "/apim/dashboard/plans/#{plan.id}.json", params: { requestable: true }
      expect(response.parsed_body["plans"]).to include(
        include("id" => plan.id, "requestable" => true),
      )

      DiscourseApim::Sync.new.catalogue
      expect(plan.reload.requestable).to eq(true)
    end
  end

  describe "#update_report" do
    before do
      SiteSetting.discourse_apim_reports_enabled = true
      SiteSetting.discourse_apim_team_group = staff_group.id
    end

    def report_for(user)
      sign_in(user)
      get "/apim/dashboard.json"
      response.parsed_body["report"]
    end

    it "comes as often as each person chooses, and only to your team unless they ask" do
      expect(report_for(staff)).to eq(
        "choices" => %w[weekly monthly never],
        "frequency" => "monthly",
        "email" => staff.email,
      )
      expect(report_for(admin)).to include("frequency" => "never")

      put "/apim/dashboard/report.json", params: { frequency: "weekly" }
      expect(response.parsed_body["report"]).to include("frequency" => "weekly")
      expect(report_for(staff)).to include("frequency" => "monthly")

      put "/apim/dashboard/report.json", params: { frequency: "hourly" }
      expect(response.status).to eq(422)

      SiteSetting.discourse_apim_reports_enabled = false
      expect(report_for(staff)).to be_nil
    end
  end

  describe "#example_report" do
    before do
      SiteSetting.discourse_apim_reports_enabled = true
      SiteSetting.discourse_apim_team_group = staff_group.id
    end

    def report_for(user)
      sign_in(user)
      get "/apim/dashboard.json"
      response.parsed_body["report"]
    end

    it "can be tried first" do
      sign_in(admin)
      post "/apim/dashboard/report/example.json"

      expect(ActionMailer::Base.deliveries.sole).to have_attributes(
        to: [admin.email],
        subject: include("API summary for"),
      )
      expect(report_for(admin)).to include("frequency" => "never")
    end
  end
end
