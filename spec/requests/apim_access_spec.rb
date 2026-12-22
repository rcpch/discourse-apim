# frozen_string_literal: true

RSpec.describe ApimController do
  # Enough of Azure APIM to sign up and read keys back
  let(:azure) do
    Class
      .new do
        attr_reader :users, :subscriptions

        def initialize
          @users = {}
          @subscriptions = {}
        end

        def list_products
          [
            {
              "id" => "/products/growth",
              "name" => "growth",
              "properties" => {
                "displayName" => "Growth",
                "approvalRequired" => false,
              },
            },
            {
              "id" => "/products/paid",
              "name" => "paid",
              "properties" => {
                "displayName" => "Paid",
                "approvalRequired" => true,
              },
            },
          ]
        end

        def find_user(user:)
          @users[user]
        end

        def find_user_by_email(email:)
          @users.values.find { |u| u["properties"]["email"].casecmp?(email) }
        end

        def list_subscriptions_for_user(user:)
          raise AzureAPIMError.new("User not found", "ResourceNotFound") unless @users[user]
          @subscriptions.values.select { |s| s["owner"] == user }
        end

        def create_or_update_user(user:, email:, first_name:, last_name:)
          @users[user] = {
            "name" => user,
            "properties" => {
              "email" => email,
              "firstName" => first_name,
              "lastName" => last_name,
            },
          }
        end

        def create_subscription_to_product(user:, product:, email:)
          sid = "#{product}-#{user}"
          @subscriptions[sid] = {
            "name" => sid,
            "owner" => user,
            "properties" => {
              "scope" => "/products/#{product}",
              "state" => "active",
            },
          }
        end

        def show_api_keys(sid:)
          { "primaryKey" => "key for #{sid}" }
        end
      end
      .new
  end

  fab!(:jane) { Fabricate(:user, email: "jane.smith@example.com") }
  fab!(:lookalike) { Fabricate(:user, email: "jane7smith@example.com") }
  fab!(:admin)

  let(:old_id) { "jane-smith-example-com" }
  let(:janes_key) { "key for growth-#{old_id}" }

  before { AzureAPIM.stubs(:instance).returns(azure) }

  def add_azure_account(id, email:, first_name: "x", last_name: "y")
    azure.create_or_update_user(
      user: id,
      email: email,
      first_name: first_name,
      last_name: last_name,
    )
    azure.create_subscription_to_product(user: id, product: "growth", email: email)
  end

  def store_id(owner, id)
    owner.custom_fields["apim"] = { "username" => id }
    owner.save_custom_fields
  end

  def stored(owner)
    owner.class.find(owner.id).custom_fields["apim"]
  end

  def key_for(path)
    post "/apim/#{path}/products/growth/showCredentials.json"
    response.status == 200 ? response.parsed_body["primaryKey"] : response.status
  end

  def user_key(user)
    sign_in(user)
    key_for("users/#{user.username}")
  end

  def sign_up(user)
    sign_in(user)
    post "/apim/users/#{user.username}/products/growth.json"
    expect(response.status).to eq(201)
  end

  describe "users" do
    it "keeps showing people the key they already have" do
      add_azure_account(old_id, email: "Jane.Smith@example.com")
      store_id(jane, old_id)

      expect(user_key(jane)).to eq(janes_key)
      expect(stored(jane)).to eq("username" => old_id, "confirmed" => true)
    end

    it "never shows someone's key to a person with a similar email" do
      add_azure_account(old_id, email: jane.email)
      store_id(jane, old_id)
      store_id(lookalike, old_id)

      expect(user_key(lookalike)).to eq(404)

      get "/apim/users/#{lookalike.username}.json"
      expect(response.parsed_body["api_keys"].map { |k| k["enabled"] }).to eq([false])

      expect(user_key(jane)).to eq(janes_key)
    end

    it "gives people with similar emails separate accounts" do
      add_azure_account(old_id, email: jane.email)
      store_id(lookalike, old_id)

      sign_up(lookalike)

      expect(user_key(lookalike)).to match(/\Akey for growth-discourse-user-#{lookalike.id}-\h{8}\z/)
      expect(azure.find_user(user: old_id).dig("properties", "email")).to eq(jane.email)
      expect(user_key(jane)).to eq(janes_key)
    end

    it "does not trust an unconfirmed ID after a change of email" do
      add_azure_account(old_id, email: jane.email)
      store_id(lookalike, old_id)
      lookalike.update!(email: "someone@example.org")

      expect(user_key(lookalike)).to eq(404)
    end

    it "keeps a confirmed account when its owner changes email, even if the old one is reused" do
      add_azure_account(old_id, email: jane.email)
      expect(user_key(jane)).to eq(janes_key)

      jane.update!(email: "jane@example.org")
      newcomer = Fabricate(:user, email: "jane.smith@example.com")

      expect(user_key(newcomer)).to eq(404)
      expect(user_key(jane)).to eq(janes_key)
    end

    it "uses the same account for every sign up" do
      2.times { sign_up(lookalike) }

      expect(azure.users.size).to eq(1)
    end

    it "gives people who come back with a new Discourse account their Azure account back" do
      sign_up(lookalike)
      original_key = user_key(lookalike)
      email = lookalike.email
      UserDestroyer.new(admin).destroy(lookalike)
      returner = Fabricate(:user, email: email)

      sign_up(returner)

      expect(azure.users.size).to eq(1)
      expect(user_key(returner)).to eq(original_key)
    end
  end

  describe "signing up" do
    it "refuses plans that need approval, and ones that don't exist" do
      sign_in(jane)

      %w[paid Paid nonsense].each do |product|
        post "/apim/users/#{jane.username}/products/#{product}.json"
        expect(response.status).to eq(404)
      end
      expect(azure.users).to be_empty
    end

    it "does not reactivate a suspended key" do
      sign_up(jane)
      subscription = azure.subscriptions.values.sole
      subscription["properties"]["state"] = "suspended"

      post "/apim/users/#{jane.username}/products/growth.json"

      expect(response.status).to eq(403)
      expect(azure.subscriptions.values.sole["properties"]["state"]).to eq("suspended")
    end

    it "lets an admin sign a group up to a plan that needs approval" do
      group = Fabricate(:group, name: "customer")
      sign_in(admin)

      post "/apim/groups/customer/products/paid.json"

      expect(response.status).to eq(201)
    end
  end

  describe "groups" do
    fab!(:team1) { Fabricate(:group, name: "team1") }
    fab!(:team2) { Fabricate(:group, name: "team2") }
    fab!(:member2) { Fabricate(:user).tap { |user| team2.add(user) } }

    def add_team1_account
      add_azure_account(
        "team-",
        email: "team-@discourse-group-placeholders.rcpch.ac.uk",
        first_name: "team1",
        last_name: "discourse group",
      )
    end

    it "keeps groups with similar names apart" do
      add_team1_account
      store_id(team1, "team-")
      store_id(team2, "team-")

      sign_in(member2)
      expect(key_for("groups/team2")).to eq(404)

      sign_in(admin)
      expect(key_for("groups/team1")).to eq("key for growth-team-")
      post "/apim/groups/team2/products/growth.json"
      expect(response.status).to eq(201)

      sign_in(member2)
      expect(key_for("groups/team2")).to match(/\Akey for growth-discourse-group-#{team2.id}-\h{8}\z/)
    end

    it "keeps using an ID an admin chose before IDs were confirmed" do
      add_azure_account("made-by-hand", email: "customer@example.org")
      store_id(team2, "made-by-hand")

      sign_in(member2)
      expect(key_for("groups/team2")).to eq("key for growth-made-by-hand")
    end

    it "lets an admin choose the ID, and tells them when there isn't one" do
      add_team1_account
      sign_in(admin)

      get "/apim/groups/team2.json"
      expect(response.parsed_body["username"]).to eq("")

      put "/apim/groups/team2/username.json", params: { username: "team-" }
      expect(response.status).to eq(200)
      expect(key_for("groups/team2")).to eq("key for growth-team-")
    end
  end
end
