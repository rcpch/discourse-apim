# frozen_string_literal: true

module DiscourseApim
  # How often someone hears about one owner's keys. The owner is a person, or a
  # group, whose members each choose for themselves. A group can also add shared
  # mailboxes, which have an email address instead of a user. For the team's report on
  # every customer, there's no owner and "team" is set.
  class Recipient < ActiveRecord::Base
    self.table_name = "discourse_apim_recipients"

    FREQUENCIES = %w[weekly monthly attention never]
    # There are no alerts about every customer at once, so nothing would need attention
    TEAM_FREQUENCIES = %w[weekly monthly never]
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

    # Everyone who could hear about these owners' keys. Rows aren't saved until they're needed.
    def self.everyone_for(*owners)
      groups, people = owners.partition { |owner| owner.is_a?(Group) }
      members = GroupUser.where(group_id: groups).pluck(:group_id, :user_id)
      pairs = [
        *people.map { |person| [{ owner_user_id: person.id }, person.id] },
        *members.map { |group_id, user_id| [{ owner_group_id: group_id }, user_id] },
      ]
      users =
        User
          .where(id: pairs.map(&:last))
          .real
          .activated
          .not_staged
          .not_suspended
          .includes(:user_option, :user_stat)
          .index_by(&:id)

      saved = where(owner_group_id: groups).or(where(owner_user_id: people)).to_a
      mailboxes, choices = saved.partition(&:mailbox?)
      choices =
        choices.index_by do |choice|
          [choice.slice(:owner_user_id, :owner_group_id).compact.symbolize_keys, choice.user_id]
        end

      recipients =
        pairs.filter_map do |owner, user_id|
          next if !(user = users[user_id])

          recipient = choices[[owner, user_id]] || new(frequency: default_frequency(user), **owner)
          recipient.user = user
          recipient
        end
      recipients + mailboxes.select(&:confirmed_at)
    end

    def self.for_team(user)
      find_or_initialize_by(user_id: user.id, team: true) do |recipient|
        recipient.frequency = team_frequency(user)
      end
    end

    # Your API team, and anyone else who's chosen to get the team's report
    def self.everyone_on_team
      chosen = where(team: true).select(:user_id)
      group = GroupUser.where(group_id: DiscourseApim.team&.id).select(:user_id)
      users = User.where(id: chosen).or(User.where(id: group))

      users
        .real
        .activated
        .not_staged
        .not_suspended
        .select { |user| user.guardian.can_see_apim_dashboard? }
        .map { |user| for_team(user) }
    end

    # Others who can see the dashboard might have nothing to do with the API, so they only get
    # it if they ask
    def self.team_frequency(user)
      return "never" if !GroupUser.exists?(group_id: DiscourseApim.team&.id, user_id: user.id)

      frequency = default_frequency(user)
      TEAM_FREQUENCIES.include?(frequency) ? frequency : "never"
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

    def choices
      team? ? self.class.choices & TEAM_FREQUENCIES : self.class.choices
    end

    # What they'll actually get, if their choice isn't one this site offers
    def current_choice
      return frequency if choices.include?(frequency)
      wants_alerts? && choices.include?("attention") ? "attention" : "never"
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
      return user&.guardian&.can_see_apim_dashboard? && !user.suspended? if team?
      return false if owner.blank?
      return confirmed_at.present? if mailbox?
      return false if user.blank? || user.suspended?
      member?
    end

    def member?
      owner_user_id == user_id || GroupUser.exists?(group_id: owner_group_id, user_id: user_id)
    end

    def can_be_emailed?
      return false if address.blank?
      mailbox? || user.user_stat.nil? ||
        user.user_stat.bounce_score < SiteSetting.bounce_score_threshold
    end

    def send_team_report(frequency, period = TimeWindows.latest(frequency))
      report = TeamReport.new(user.guardian, frequency, period)
      Email::Sender.new(Mailer.team_report(self, report), :apim_team_report, user).send
    end

    def locale
      user&.effective_locale || SiteSetting.default_locale
    end
  end
end

# == Schema Information
#
# Table name: discourse_apim_recipients
#
#  id             :bigint           not null, primary key
#  confirmed_at   :datetime
#  email          :string
#  frequency      :string           not null
#  go_live_until  :date
#  idle_notice_at :datetime
#  last_period    :string
#  team           :boolean          default(FALSE), not null
#  token          :string           not null
#  created_at     :datetime         not null
#  updated_at     :datetime         not null
#  invited_by_id  :integer
#  owner_group_id :integer
#  owner_user_id  :integer
#  user_id        :integer
#
# Indexes
#
#  idx_discourse_apim_recipients_mailbox     (owner_group_id,email) UNIQUE WHERE ((owner_group_id IS NOT NULL) AND (email IS NOT NULL))
#  idx_discourse_apim_recipients_member      (owner_group_id,user_id) UNIQUE WHERE ((owner_group_id IS NOT NULL) AND (user_id IS NOT NULL))
#  idx_discourse_apim_recipients_personal    (owner_user_id,user_id) UNIQUE WHERE (owner_user_id IS NOT NULL)
#  idx_discourse_apim_recipients_team        (user_id) UNIQUE WHERE team
#  index_discourse_apim_recipients_on_token  (token) UNIQUE
#
