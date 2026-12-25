# frozen_string_literal: true

module DiscourseApim
  # Your team asking whether somebody still needs a key that nobody's using. They're asked about
  # all of theirs together, so those have the same token, which is in the link they're emailed.
  class IdleCheck < ActiveRecord::Base
    self.table_name = "discourse_apim_idle_checks"

    # If they've said that they still need it
    ASK_AGAIN_AFTER = 1.year

    belongs_to :key, class_name: "DiscourseApim::Key"
    belongs_to :user, optional: true
    # Why the key was turned off, if this is what led to it
    belongs_to :notice, class_name: "DiscourseApim::OwnerNotice", optional: true

    # Customers say whether it's kept or declined, unless it's used first. If they don't, your
    # team can turn it off, which makes it unanswered. It's closed if that happened some other way.
    enum :outcome, %w[kept declined used unanswered closed].index_by(&:itself)

    scope :open, -> { where(outcome: nil) }

    # The latest one, if they have the right link or don't need one
    def self.to_answer(key_id, token)
      where({ key_id:, token: }.compact).order(:id).last
    end

    # For what can happen without anybody answering
    def self.resolve_finished
      open.where(key_id: Key.where.not(state: "active")).resolve_all("closed")

      used =
        joins(:key).where(
          "discourse_apim_keys.last_called_at > discourse_apim_idle_checks.created_at - ? * INTERVAL '1 second'",
          Health::IDLE_AFTER.to_i,
        )
      open.where(id: used).resolve_all("used")
    end

    def self.resolve_all(outcome)
      update_all(outcome:, resolved_at: Time.now)
    end

    def resolve(outcome, **details)
      update!(outcome:, resolved_at: Time.now, **details)
    end

    # Whether it still matters what they say. It can take an update or two to find out that it
    # doesn't.
    def waiting?
      outcome.nil? && key.active? && !used_since?
    end

    def overdue?
      waiting? && due_on < TimeWindows.today
    end

    # Because of this, and nobody's done anything about the key since
    def turned_off?
      notice.present? && notice.resolved_at.nil? && key.state == "suspended"
    end

    # So it's too soon to ask about the same key again
    def recent?
      outcome.nil? || (kept? && resolved_at > ASK_AGAIN_AFTER.ago)
    end

    private

    # Nobody had used it for a while when they were asked, so any call since then is a new one.
    # Azure can take hours to tell us about those.
    def used_since?
      key.last_called_at.present? && key.last_called_at > created_at - Health::IDLE_AFTER
    end
  end
end

# == Schema Information
#
# Table name: discourse_apim_idle_checks
#
#  id          :bigint           not null, primary key
#  due_on      :date             not null
#  email       :string
#  outcome     :string
#  resolved_at :datetime
#  token       :string           not null
#  created_at  :datetime         not null
#  updated_at  :datetime         not null
#  key_id      :bigint           not null
#  notice_id   :bigint
#  user_id     :integer          not null
#
# Indexes
#
#  idx_discourse_apim_idle_checks_open         (key_id) UNIQUE WHERE (outcome IS NULL)
#  index_discourse_apim_idle_checks_on_key_id  (key_id)
#  index_discourse_apim_idle_checks_on_token   (token)
#
