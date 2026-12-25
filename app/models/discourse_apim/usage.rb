# frozen_string_literal: true

module DiscourseApim
  # Calls made with one key in one UTC day or hour. There's no row if there were none.
  class Usage < ActiveRecord::Base
    self.table_name = "discourse_apim_usages"

    # By response code: blocked is 401, 403 and 429, failed is 500 and over, and other is
    # any other error, such as 400, 404 and 422
    KINDS = %w[success blocked failed other]
    TOTAL = "success + blocked + failed + other"
    REJECTED = "blocked + failed + other"
    HOURLY_RETENTION = 40.days

    belongs_to :key, class_name: "DiscourseApim::Key"

    scope :daily, -> { where(hourly: false) }
    scope :hourly, -> { where(hourly: true) }
    scope :between, ->(from, to) { where(starts_at: from...to) }
    # Leaves out calls from before a key was moved to the plan it's on now, as they don't count
    # towards what that allows. For daily figures, that's from the day after.
    scope :on_current_plan,
          -> do
            joins(:key).where(
              "discourse_apim_keys.plan_changed_at IS NULL OR starts_at > discourse_apim_keys.plan_changed_at",
            )
          end

    def self.calls
      sum(Arel.sql(TOTAL)).to_i
    end

    def self.rejected
      sum(Arel.sql(REJECTED)).to_i
    end

    # For a grouped query
    def self.calls_by_group
      sum(Arel.sql(TOTAL))
    end

    # { [key ID, first of the month] => successful calls }
    def self.successful_by_month
      group(:key_id, Arel.sql("DATE_TRUNC('month', starts_at)::date")).sum(:success)
    end
  end
end

# == Schema Information
#
# Table name: discourse_apim_usages
#
#  id         :bigint           not null, primary key
#  average_ms :float
#  blocked    :integer          default(0), not null
#  failed     :integer          default(0), not null
#  hourly     :boolean          not null
#  other      :integer          default(0), not null
#  starts_at  :datetime         not null
#  success    :integer          default(0), not null
#  key_id     :bigint           not null
#
# Indexes
#
#  idx_discourse_apim_usages_unique                     (key_id,hourly,starts_at) UNIQUE
#  index_discourse_apim_usages_on_hourly_and_starts_at  (hourly,starts_at)
#
