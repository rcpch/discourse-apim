# frozen_string_literal: true

module DiscourseApim
  # What the reference says about an API, or one of its endpoints, to one person
  class ReferencePage
    MOST_TOPICS = 5

    alias read_attribute_for_serialization public_send

    attr_reader :api, :operation

    def initialize(guardian, api, operation = nil)
      @guardian = guardian
      @api = api
      @operation = operation
    end

    # Which of their keys would work
    def keys
      return [] if !@guardian.authenticated?

      @keys ||=
        Key
          .usable_by(@guardian.user)
          .includes(:plan, :api, :user, :group)
          .select { |key| key.api_ids.include?(api.azure_id) }
    end

    # Where to get one if none of them would. nil if they can't by themselves.
    def sign_up_path
      return if !@guardian.authenticated? || keys.any? || !self_service?
      DiscourseApim.owner_path(@guardian.user)
    end

    # What people here have said about an endpoint
    def topics
      return [] if !search_term

      Search
        .execute("#{search_term} order:latest", guardian: @guardian, type_filter: "topic")
        .posts
        .map(&:topic)
        .uniq
        .first(MOST_TOPICS)
    end

    def search_path
      "/search?#{{ q: search_term }.to_query}" if search_term
    end

    private

    def self_service?
      Plan.offered.where(self_service: true).any? { |plan| plan.api_ids.include?(api.azure_id) }
    end

    # Its address up to the first parameter, if that's enough to go by
    def search_term
      address = operation.path[/\A[^{*]+/].to_s
      "\"#{address}\"" if address.length >= 3 && @guardian.can_search?
    end
  end
end
