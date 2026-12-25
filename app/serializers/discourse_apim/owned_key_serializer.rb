# frozen_string_literal: true

module DiscourseApim
  # A key as its owner sees it
  class OwnedKeySerializer < ApplicationSerializer
    attributes :id,
               :name,
               :reference,
               :organisation,
               :purpose,
               :status,
               :active,
               :last_called_at,
               :calls,
               :rejected,
               :previous_calls,
               :average_ms,
               :known_from,
               :problem,
               :year,
               :needs_attention,
               :api_problems,
               :rate_calls,
               :rate_seconds,
               :quota_calls,
               :quota_seconds,
               :replacing_since,
               :leaked,
               :can_reveal,
               :days,
               :endpoints,
               :problems,
               :problems_known_from

    has_many :apis, serializer: BasicApiSerializer, embed: :objects
    has_many :plans_to_request, serializer: PlanSerializer, embed: :objects
    has_many :years, serializer: YearlyUsageSerializer, embed: :objects
    has_one :allowance, serializer: AllowanceSerializer, embed: :objects
    has_one :first_call, serializer: FirstCallSerializer, embed: :objects
    has_one :idle_check, serializer: IdleCheckSerializer, embed: :objects
    has_one :notice, serializer: OwnerNoticeSerializer, embed: :objects
    has_one :plan_request, serializer: PlanRequestSerializer, embed: :objects

    delegate :key, :stats, to: :object, private: true
    delegate :plan, to: :key, private: true
    delegate :year, :days, :endpoints, :problems, :problems_known_from, to: :object
    delegate :id,
             :name,
             :organisation,
             :purpose,
             :last_called_at,
             :replacing_since,
             :idle_check,
             :notice,
             :plan_request,
             to: :key
    delegate :status,
             :calls,
             :rejected,
             :previous_calls,
             :average_ms,
             :problem,
             :leaked,
             :allowance,
             to: :stats
    delegate :rate_calls, :rate_seconds, :quota_calls, :quota_seconds, to: :plan

    def reference
      key.azure_id
    end

    def active
      key.active?
    end

    def known_from
      stats.known_from&.to_date
    end

    def needs_attention
      stats.needs_attention?
    end

    # So they can tell that it isn't something they've done
    def api_problems
      object.api_problems.map do |problem|
        ApiProblemSerializer.new(problem, scope:, key:, root: false).as_json
      end
    end

    def can_reveal
      key.active? && scope.can_reveal_apim_key?(key)
    end

    def include_rate_calls?
      plan.present?
    end
    alias include_rate_seconds? include_rate_calls?

    # If we keep track of it, it's in the allowance
    def include_quota_calls?
      plan.present? && !plan.quota_tracked?
    end
    alias include_quota_seconds? include_quota_calls?
  end
end
