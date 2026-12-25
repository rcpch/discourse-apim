# frozen_string_literal: true

module DiscourseApim
  require "securerandom"
  require_relative "azure_apim"

  # Works out which Azure APIM user belongs to a Discourse user or group.
  #
  # IDs used to be made by replacing everything except letters in an email address
  # or group name with "-", so different people could be given the same ID. We only
  # use one of those once Azure's own record shows it belongs to the person asking,
  # then mark it as confirmed so we don't have to check again.
  class AzureUserId
    FIELD = "apim"
    GROUP_LAST_NAME = "discourse group"

    # nil if there's no Azure user we can be sure belongs to them
    def self.find(owner)
      new(owner).find
    end

    def self.find_or_create(owner)
      new(owner).find_or_create
    end

    # For an admin's explicit choice, which we don't second guess
    def self.confirm(owner, id)
      new(owner).confirm(id)
    end

    def initialize(owner)
      @owner = owner
    end

    def find
      fields = @owner.custom_fields[FIELD] || {}
      id = fields["username"].presence
      return id if id && fields["confirmed"]

      id ||= derived_id
      confirm(id) if theirs?(id)
    end

    def find_or_create
      # Two sign ups at once must not end up with two different IDs
      DistributedMutex.synchronize("discourse-apim-user-id-#{type}-#{@owner.id}") do
        @owner.clear_custom_fields
        find || confirm(id_for_same_email || new_id)
      end
    end

    def confirm(id)
      fields = @owner.custom_fields[FIELD] || {}
      @owner.custom_fields[FIELD] = fields.merge("username" => id, "confirmed" => true)
      @owner.save_custom_fields
      id
    end

    private

    def group?
      @owner.is_a?(Group)
    end

    def type
      group? ? "group" : "user"
    end

    # Random so that another Discourse using the same APIM (eg. local dev) can't clash
    def new_id
      "discourse-#{type}-#{@owner.id}-#{SecureRandom.hex(4)}"
    end

    # Someone who deleted their Discourse account and came back still has an Azure
    # user, and Azure won't let us create another with the same email address
    def id_for_same_email
      return if group?

      id = AzureApim.instance.find_user_by_email(email: @owner.email)&.fetch("name")
      id if id && others_with(id).none? { |fields| fields["confirmed"] }
    end

    def derived_id
      (group? ? @owner.name : @owner.email).gsub(/[^A-Z,a-z]+/, "-")
    end

    def theirs?(id)
      others = others_with(id)
      return false if others.any? { |fields| fields["confirmed"] }

      # Only an admin can have given a group an ID that isn't derived from its name
      return true if group? && id != derived_id && others.empty?

      azure_user = AzureApim.instance.find_user(user: id)
      return false unless azure_user

      details = azure_user["properties"]

      if group?
        details["firstName"] == @owner.name && details["lastName"] == GROUP_LAST_NAME
      else
        details["email"].to_s.casecmp?(@owner.email)
      end
    end

    def others_with(id)
      model = group? ? GroupCustomField : UserCustomField

      model
        .where(name: FIELD)
        .where.not("#{type}_id" => @owner.id)
        .pluck(:value)
        .filter_map do |value|
          JSON.parse(value)
        rescue StandardError
          nil
        end
        .select { |fields| fields["username"] == id }
    end
  end
end
