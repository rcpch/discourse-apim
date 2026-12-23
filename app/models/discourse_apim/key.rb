# frozen_string_literal: true

module DiscourseApim
  # An Azure APIM subscription. Never holds the key itself, only what we know about it.
  class Key < ActiveRecord::Base
    self.table_name = "discourse_apim_keys"

    SLOTS = %w[primary secondary]

    belongs_to :user, optional: true
    belongs_to :group, optional: true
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

    validates :guide_calls_per_month,
              numericality: {
                greater_than: 0,
                less_than: 1_000_000_000,
              },
              allow_nil: true

    scope :owned_by, ->(owner) { where(owner.is_a?(Group) ? :group_id : :user_id => owner.id) }

    # Working keys that someone can use, whether they're their own or a group's
    def self.usable_by(user)
      groups = GroupUser.where(user_id: user.id).select(:group_id)
      where(state: "active").where(user_id: user.id).or(where(state: "active", group_id: groups))
    end

    def owner
      group || user
    end

    # What it can call
    def api_ids
      return plan&.api_ids || [] if plan_azure_id
      api_azure_id ? [api_azure_id] : Api.pluck(:azure_id)
    end

    def active?
      state == "active"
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

    def rejected_share(from, to = Time.now.utc)
      total, rejected =
        usages
          .hourly
          .between(from, to)
          .pick(Arel.sql("SUM(#{Usage::TOTAL})"), Arel.sql("SUM(#{Usage::REJECTED})"))
      total.to_i.zero? ? 0 : rejected.to_f / total
    end
  end
end
