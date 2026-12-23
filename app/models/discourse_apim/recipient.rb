# frozen_string_literal: true

module DiscourseApim
  # How often someone hears about one owner's keys. The owner is a person, or a
  # group, whose members each choose for themselves. A group can also add shared
  # mailboxes, which have an email address instead of a user.
  class Recipient < ActiveRecord::Base
    self.table_name = "discourse_apim_recipients"

    FREQUENCIES = %w[weekly monthly attention never]
    GO_LIVE_DAYS = 14
    MAX_MAILBOXES = 5

    belongs_to :user, optional: true
    belongs_to :owner_user, class_name: "User", optional: true
    belongs_to :owner_group, class_name: "Group", optional: true

    validates :frequency, inclusion: { in: FREQUENCIES }
    validates :email, email: true, if: :mailbox?

    before_create { self.token ||= SecureRandom.hex(32) }

    scope :for_owner, ->(owner) { where(owner_columns(owner)) }
    scope :mailboxes, -> { where.not(email: nil) }

    # The ones that would do something on this site
    def self.choices
      [
        *(%w[weekly monthly] if SiteSetting.discourse_apim_reports_enabled),
        *("attention" if SiteSetting.discourse_apim_alerts_enabled),
        "never",
      ]
    end

    def self.owner_columns(owner)
      owner.is_a?(Group) ? { owner_group_id: owner.id } : { owner_user_id: owner.id }
    end

    def self.for_user(user, owner)
      for_owner(owner).find_or_initialize_by(user_id: user.id) do |recipient|
        recipient.frequency = default_frequency(user)
      end
    end

    # Everyone who could hear about an owner's keys. Rows aren't saved until they're needed.
    def self.everyone_for(owner)
      users = User.where(id: owner.is_a?(Group) ? owner.group_users.select(:user_id) : owner.id)
      users = users.real.activated.not_staged.not_suspended.includes(:user_option, :user_stat).to_a
      existing = for_owner(owner).where.not(user_id: nil).index_by(&:user_id)

      people =
        users.map do |user|
          existing[user.id] ||
            new(user: user, frequency: default_frequency(user), **owner_columns(owner))
        end

      people + for_owner(owner).mailboxes.where.not(confirmed_at: nil).to_a
    end

    def self.default_frequency(user)
      never = UserOption.email_level_types[:never]
      option = user.user_option

      # Discourse's "don't send me any email" sets both of these
      return "never" if option&.email_level == never && option&.email_messages_level == never

      SiteSetting.discourse_apim_default_report_frequency
    end

    # Discourse doesn't tell us when a person or group is deleted
    def self.delete_orphans
      where.not(user_id: nil).where.not(user_id: User.select(:id)).delete_all
      where.not(owner_user_id: nil).where.not(owner_user_id: User.select(:id)).delete_all
      where.not(owner_group_id: nil).where.not(owner_group_id: Group.select(:id)).delete_all
    end

    def owner
      owner_group || owner_user
    end

    # What they'll actually get, if their choice isn't one this site offers
    def current_choice
      return frequency if self.class.choices.include?(frequency)
      wants_alerts? && self.class.choices.include?("attention") ? "attention" : "never"
    end

    def mailbox?
      email.present?
    end

    def address
      email || user&.email
    end

    def go_live_watch?(today = TimeWindows.today)
      go_live_until.present? && go_live_until >= today
    end

    def report_frequency(today = TimeWindows.today)
      return "daily" if go_live_watch?(today)
      frequency if %w[weekly monthly].include?(frequency)
    end

    def wants_alerts?
      go_live_watch? || frequency != "never"
    end

    # Someone who has left the group shouldn't keep hearing about its keys
    def entitled?
      return false if owner.blank?
      return confirmed_at.present? if mailbox?
      return false if user.blank? || user.suspended?
      owner_user_id == user_id || GroupUser.exists?(group_id: owner_group_id, user_id: user_id)
    end

    def can_be_emailed?
      return false if address.blank?
      mailbox? || user.user_stat.nil? ||
        user.user_stat.bounce_score < SiteSetting.bounce_score_threshold
    end

    def locale
      user&.effective_locale || SiteSetting.default_locale
    end
  end
end
