# frozen_string_literal: true

module DiscourseApim
  # An Azure APIM subscription. Never holds the key itself, only what we know about it.
  class Key < ActiveRecord::Base
    self.table_name = "discourse_apim_keys"

    SLOTS = %w[primary secondary]

    # What's been agreed about paying. Azure doesn't record it, so somebody here has to.
    ARRANGEMENTS = %w[paying free ours]

    MAX_ORGANISATION_LENGTH = 200
    MAX_PURPOSE_LENGTH = 2000

    # Azure needs an email address for groups too, so we make one up
    GROUP_EMAIL_HOST = "discourse-group-placeholders"

    NOT_INVITED = { invited_email: nil, invited_by_id: nil, invited_at: nil }

    belongs_to :user, optional: true
    belongs_to :group, optional: true
    belongs_to :invited_by, class_name: "User", optional: true
    belongs_to :plan,
               class_name: "DiscourseApim::Plan",
               foreign_key: :plan_azure_id,
               primary_key: :azure_id,
               optional: true
    belongs_to :api,
               class_name: "DiscourseApim::Api",
               foreign_key: :api_azure_id,
               primary_key: :azure_id,
               optional: true
    has_many :usages, class_name: "DiscourseApim::Usage", dependent: :delete_all
    has_many :alerts, class_name: "DiscourseApim::Alert", dependent: :delete_all
    # "errors" is taken, as Rails uses it for validation
    has_many :call_errors, class_name: "DiscourseApim::CallError", dependent: :delete_all
    has_many :endpoint_usages, class_name: "DiscourseApim::EndpointUsage", dependent: :delete_all
    has_many :notes, class_name: "DiscourseApim::Note", dependent: :delete_all
    has_many :notices, class_name: "DiscourseApim::OwnerNotice", dependent: :delete_all
    has_many :open_notices,
             -> { where(resolved_at: nil).order(:id) },
             class_name: "DiscourseApim::OwnerNotice"
    has_many :idle_checks, class_name: "DiscourseApim::IdleCheck", dependent: :delete_all
    # The last time its owner was asked whether they still need it
    has_one :idle_check,
            -> { order(id: :desc) },
            class_name: "DiscourseApim::IdleCheck",
            inverse_of: :key
    # One that's still waiting for an answer
    has_one :plan_request, -> { pending }, class_name: "ReviewableApimPlanRequest", as: :target

    validates :guide_calls_per_month,
              numericality: {
                greater_than: 0,
                less_than: 1_000_000_000,
              },
              allow_nil: true
    validates :arrangement, inclusion: { in: ARRANGEMENTS }, allow_nil: true
    validates :organisation, length: { maximum: MAX_ORGANISATION_LENGTH }
    validates :contact, format: { with: EmailAddressValidator.email_regex }, allow_nil: true
    validates :purpose, length: { maximum: MAX_PURPOSE_LENGTH }

    before_save :keep_keys_out_of_details
    before_save :forget_invitation, if: :owner_changing?

    scope :owned_by, ->(owner) { where(owner.is_a?(Group) ? :group_id : :user_id => owner.id) }
    # For somebody your team has invited to join. That's until the invitation runs out, or
    # whoever sent it withdraws it on their own page.
    scope :waiting_for_owner,
          -> do
            withdrawn = Invite.only_deleted.where(<<~SQL)
              invites.email = discourse_apim_keys.invited_email
                AND invites.invited_by_id = discourse_apim_keys.invited_by_id
            SQL
            where(invited_email: Invite.where(expires_at: Time.now..).select(:email)).where.not(
              withdrawn.arel.exists,
            )
          end
    # Your team hasn't said who has these, so it goes by whose name they're in
    scope :owner_not_chosen, -> { where(assigned: false).where.not(id: Key.waiting_for_owner) }

    # Discourse's review queue can't show anything with colons in this
    def self.polymorphic_name
      "DiscourseApimKey"
    end

    # Someone's own keys and their groups'
    def self.held_by(user)
      where(user_id: user.id).or(
        where(group_id: GroupUser.where(user_id: user.id).select(:group_id)),
      )
    end

    # The ones of those that work
    def self.usable_by(user)
      held_by(user).where(state: "active")
    end

    def owner
      group || user
    end

    # nil is for nobody, which leaves it to be matched by email address again
    def give_to(owner)
      group = owner if owner.is_a?(Group)
      assign_attributes(group:, user: (owner if !group), assigned: owner.present?)
    end

    def owner_changing?
      will_save_change_to_user_id? || will_save_change_to_group_id?
    end

    # It'll be theirs once they've joined
    def wait_for(email, invited_by:)
      update!(invited_email: email, invited_by:, invited_at: Time.now)
    end

    def forget_invitation
      assign_attributes(NOT_INVITED)
    end

    # Whoever uses it, as best we know
    def customer
      return DiscourseApim.owner_name(owner) if owner
      name_in_azure || azure_contact || display_name.presence || azure_id
    end

    # Ones made by hand are often named after the customer. nil if we made it, as we name those
    # after the plan and email address.
    def name_in_azure
      name = display_name.presence
      name if azure_user_email.blank? || name&.exclude?(azure_user_email)
    end

    # nil if it's one we made up, as Azure needs an address for a group too
    def azure_contact
      email = azure_user_email.presence
      email if email && email.exclude?("@#{GROUP_EMAIL_HOST}.")
    end

    # What's been agreed for this key, or else for everyone on its plan. nil if nobody's said.
    def agreed
      arrangement || plan&.agreed
    end

    # What it's expected to stay under, whether or not Azure enforces it. Compare Allowance.
    def monthly_calls
      return plan.monthly_calls if plan&.quota_tracked?
      guide_calls_per_month || plan&.guide_calls_per_month
    end

    # When its plan's limit had last reset. Azure counts from when the key was created, not from
    # the start of the month.
    def limit_reset_at(time)
      created = azure_created_at || time
      created + ((time - created) / plan.quota_seconds).floor * plan.quota_seconds
    end

    # Compared with another copy of it. Keys that aren't on a plan can be for one API.
    def same_plan?(other)
      [plan_azure_id, api_azure_id] == [other.plan_azure_id, other.api_azure_id]
    end

    # What it can call. Pass every API's ID if you're asking about lots of keys, as some can call
    # them all.
    def api_ids(every_api = nil)
      return plan&.api_ids || [] if plan_azure_id
      api_azure_id ? [api_azure_id] : every_api || Api.pluck(:azure_id)
    end

    # Which of these plans it could move to without losing anything it can call now
    def could_move_to(plans)
      apis = api_ids
      plans.select { |plan| plan.azure_id != plan_azure_id && (apis - plan.api_ids).empty? }
    end

    def active?
      state == "active"
    end

    # The last time it was used, or else when it was made. If it's older than Azure's figures, it
    # could have been used before those start. nil if there aren't any.
    def unused_since(known_from = Sync.known_from)
      last_called_at || [azure_created_at, known_from].compact.max if known_from
    end

    # For its owner. Azure's figures don't go back for ever, so "never" isn't always true.
    def describe_last_call
      since = unused_since
      wording = "never" if since == azure_created_at
      wording = "last_call" if last_called_at
      I18n.t(
        "discourse_apim.unused.#{wording || "no_calls"}",
        date: TimeWindows.describe(since.to_date),
      )
    end

    # For people who might not know what their plan's called
    def name_with_apis
      apis = plan&.api_names
      return name if apis.blank?
      I18n.t("discourse_apim.unused.name", plan: name, apis: apis.to_sentence)
    end

    # What its owner most needs to know. Once it's been turned off, they can't replace it.
    def notice
      open_notices.reverse.find { |notice| notice.suspended? != active? }
    end

    # What it's for, rather than whose it is
    def name
      plan&.name || api&.name || I18n.t("discourse_apim.all_apis")
    end

    def channel
      "/apim/keys/#{id}"
    end

    # For anyone who has just been told how to make one, and is waiting to see it
    def announce_first_call
      users = group ? GroupUser.where(group_id: group_id).pluck(:user_id) : [user_id].compact
      MessageBus.publish(channel, {}, user_ids: users) if users.any?
    end

    def spare_slot
      (SLOTS - [active_slot]).first
    end

    # Takes what Azure gives us when we ask for a key
    def remember(secrets)
      update!(fingerprints: Fingerprints.of_both(secrets), fingerprinted_at: Time.now)
    end

    # For when the one they were using has been turned off. If its spare has been replaced as
    # well, say so.
    def finish_replacing(slots = [active_slot])
      old = fingerprints.values_at(*slots.map { |slot| SLOTS.index(slot) })
      update!(
        active_slot: spare_slot,
        replacing_since: nil,
        replaced_at: Time.now,
        fingerprints: fingerprints - old,
        # So that the next update looks at its replacement
        fingerprinted_at: nil,
      )
      leaks.where("details->>'fingerprint' IN (?)", old).update_all(resolved_at: Time.now)
      notices.resolve
    end

    # It doesn't matter who's seen a key once it's been turned off, which could have been in
    # Azure. Does nothing until we've read the ones it has now.
    def resolve_leaks
      leaks
        .where.not("details->>'fingerprint' IN (?)", fingerprints)
        .update_all(resolved_at: Time.now)
    end

    # In case somebody pastes one in
    def keep_keys_out_of_details
      return if !KeyGuard.on?
      %w[organisation purpose].each do |name|
        self[name] = KeyGuard.clean(self[name]) if will_save_change_to_attribute?(name)
      end
    end

    def rejected_share(from, to = Time.now.utc)
      total, rejected =
        usages
          .hourly
          .between(from, to)
          .pick(Arel.sql("SUM(#{Usage::TOTAL})"), Arel.sql("SUM(#{Usage::REJECTED})"))
      total.to_i.zero? ? 0 : rejected.to_f / total
    end

    private

    def leaks
      alerts.open.where(kind: "leaked")
    end
  end
end

# == Schema Information
#
# Table name: discourse_apim_keys
#
#  id                    :bigint           not null, primary key
#  active_slot           :string           default("primary"), not null
#  arrangement           :string
#  assigned              :boolean          default(FALSE), not null
#  azure_created_at      :datetime
#  azure_user_email      :string
#  azure_user_name       :string
#  contact               :string
#  display_name          :string
#  fingerprinted_at      :datetime
#  fingerprints          :string           default([]), not null, is an Array
#  follow_up_after       :date
#  guide_calls_per_month :integer
#  invited_at            :datetime
#  invited_email         :string
#  last_called_at        :datetime
#  organisation          :string
#  plan_changed_at       :datetime
#  purpose               :text
#  replaced_at           :datetime
#  replacing_since       :datetime
#  state                 :string           not null
#  state_changed_at      :datetime
#  created_at            :datetime         not null
#  updated_at            :datetime         not null
#  api_azure_id          :string
#  azure_id              :string           not null
#  azure_user_id         :string
#  group_id              :integer
#  invited_by_id         :integer
#  plan_azure_id         :string
#  user_id               :integer
#
# Indexes
#
#  index_discourse_apim_keys_on_azure_id       (azure_id) UNIQUE
#  index_discourse_apim_keys_on_azure_user_id  (azure_user_id)
#  index_discourse_apim_keys_on_fingerprints   (fingerprints) USING gin
#  index_discourse_apim_keys_on_group_id       (group_id)
#  index_discourse_apim_keys_on_plan_azure_id  (plan_azure_id)
#  index_discourse_apim_keys_on_user_id        (user_id)
#
