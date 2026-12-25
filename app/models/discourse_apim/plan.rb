# frozen_string_literal: true

module DiscourseApim
  # An Azure APIM product
  class Plan < ActiveRecord::Base
    self.table_name = "discourse_apim_plans"

    validates :guide_calls_per_month,
              numericality: {
                greater_than: 0,
                less_than: 1_000_000_000,
              },
              allow_nil: true
    validates :arrangement, inclusion: { in: Key::ARRANGEMENTS }, allow_nil: true

    scope :offered, -> { where(published: true, hidden: false) }

    # Ones a customer could move to
    def self.for_customers
      offered.reject { |plan| plan.agreed == "ours" }
    end

    # Ones that customers can ask to be moved to, smallest first
    def self.requestable
      offered
        .where(requestable: true)
        .sort_by { |plan| [plan.monthly_calls || Float::INFINITY, plan.name] }
    end

    # Looks them all up at once, so that asking each plan for them doesn't
    def self.preload_api_names(plans)
      names = Api.where(azure_id: plans.flat_map(&:api_ids)).order(:name).pluck(:azure_id, :name)
      plans.each do |plan|
        plan.api_names = names.filter_map { |id, name| name if plan.api_ids.include?(id) }
      end
    end

    attr_writer :api_names

    # Quotas can also reset every few minutes, or never. We only know how many calls were
    # made each hour, and only for as far back as Azure does, so we don't keep track of
    # those.
    def quota_tracked?
      quota_calls.present? && quota_seconds >= 1.day
    end

    # What people on this plan have agreed to. If they can get a key by themselves, nobody has
    # asked them to pay.
    def agreed
      arrangement || ("free" if self_service && published)
    end

    # Calls it allows in 30 days or a month, whether that's a limit or a guide
    def monthly_calls
      quota_tracked? ? (quota_calls * 30.days.to_f / quota_seconds).round : guide_calls_per_month
    end

    def api_names
      @api_names ||= Api.where(azure_id: api_ids).order(:name).pluck(:name)
    end
  end
end

# == Schema Information
#
# Table name: discourse_apim_plans
#
#  id                    :bigint           not null, primary key
#  api_ids               :string           default([]), not null, is an Array
#  arrangement           :string
#  description           :text
#  guide_calls_per_month :integer
#  hidden                :boolean          default(FALSE), not null
#  name                  :string           not null
#  published             :boolean          default(FALSE), not null
#  quota_calls           :bigint
#  quota_seconds         :bigint
#  rate_calls            :bigint
#  rate_seconds          :bigint
#  requestable           :boolean          default(FALSE), not null
#  self_service          :boolean          default(FALSE), not null
#  created_at            :datetime         not null
#  updated_at            :datetime         not null
#  azure_id              :string           not null
#
# Indexes
#
#  index_discourse_apim_plans_on_azure_id  (azure_id) UNIQUE
#
