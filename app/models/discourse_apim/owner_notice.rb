# frozen_string_literal: true

module DiscourseApim
  # What your team has done about a key, or asked its owner to do, and why. Its owner sees it on
  # their API keys page until there's nothing left for them to do.
  class OwnerNotice < ActiveRecord::Base
    self.table_name = "discourse_apim_owner_notices"

    MAX_LENGTH = 1000

    belongs_to :key, class_name: "DiscourseApim::Key"
    belongs_to :user, optional: true

    enum :kind, %w[suspended replacement_due replaced].index_by(&:itself)

    validates :reason, presence: true, length: { maximum: MAX_LENGTH }
    validates :due_on, presence: true, if: :replacement_due?

    before_save { self.reason = KeyGuard.clean(reason) if KeyGuard.on? }

    scope :open, -> { where(resolved_at: nil) }

    def self.resolve
      open.update_all(resolved_at: Time.now)
    end

    # For what can happen without anybody saying so here
    def self.resolve_finished
      # Somebody's turned it back on in Azure
      suspended.where(key_id: Key.where(state: "active")).resolve
      # They're using the new one, as the old one can't have made a call that worked
      worked = Usage.hourly.where(success: 1..).where(<<~SQL)
        discourse_apim_usages.key_id = discourse_apim_owner_notices.key_id
          AND discourse_apim_usages.starts_at >= discourse_apim_owner_notices.created_at
      SQL
      replaced.where(worked.arel.exists).resolve
    end

    def overdue?
      due_on.present? && due_on < TimeWindows.today
    end
  end
end

# == Schema Information
#
# Table name: discourse_apim_owner_notices
#
#  id          :bigint           not null, primary key
#  due_on      :date
#  kind        :string           not null
#  new_spare   :boolean          default(FALSE), not null
#  reason      :text             not null
#  resolved_at :datetime
#  created_at  :datetime         not null
#  updated_at  :datetime         not null
#  key_id      :bigint           not null
#  user_id     :integer          not null
#
# Indexes
#
#  index_discourse_apim_owner_notices_on_key_id  (key_id)
#
