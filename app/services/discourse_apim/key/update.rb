# frozen_string_literal: true

module DiscourseApim
  # What your team knows about a customer: whose key it is, what's been agreed and what it's for
  class Key::Update
    include Service::Base

    DETAILS = %i[guide_calls_per_month arrangement organisation purpose contact]

    params do
      attribute :key_id, :integer
      attribute :owner, :string
      # Without a type, so that the model can refuse what isn't a number
      attribute :guide_calls_per_month
      attribute :arrangement, :string
      attribute :organisation, :string
      attribute :purpose, :string
      attribute :contact, :string

      before_validation do
        text = except(:key_id)
        assign_attributes(text.transform_values { |value| value.to_s.strip.presence })
      end

      validates :key_id, presence: true

      def details
        slice(*DETAILS.select { |name| provided?(name) })
      end
    end

    policy :can_manage_keys
    model :key

    model :new_owner, optional: true
    policy :owner_can_have_keys

    transaction do
      only_if(:owner_changing) do
        step :withdraw_invite
        step :change_owner
      end
      model :key, :save_details
    end

    only_if(:owner_changed) { step :log_owner }
    only_if(:guide_changed) { step :log_guide }
    only_if(:arrangement_changed) { step :log_arrangement }

    private

    def can_manage_keys(guardian:)
      guardian.can_manage_apim?
    end

    def fetch_key(params:)
      Key.find_by(id: params.key_id)
    end

    def fetch_new_owner(params:, key:)
      return key.owner if !params.provided?(:owner)
      return if !params.owner
      Group.find_by("LOWER(name) = ?", params.owner.downcase) ||
        User.real.find_by_username(params.owner)
    end

    # Blank is for nobody
    def owner_can_have_keys(params:, new_owner:)
      new_owner ? !new_owner.try(:automatic) : params.owner.nil?
    end

    # Leaving it as it was isn't a choice, so it carries on being matched by email address
    def owner_changing(key:, new_owner:)
      new_owner != key.owner
    end

    # Saving the key forgets who was invited
    def withdraw_invite(key:, guardian:)
      Key::Action::WithdrawInvite.call(key:, guardian:)
    end

    def change_owner(key:, new_owner:)
      key.give_to(new_owner)
    end

    def save_details(key:, params:)
      key.tap { key.update(params.details) }
    end

    def owner_changed(key:)
      key.saved_change_to_user_id? || key.saved_change_to_group_id?
    end

    def log_owner(key:, guardian:)
      AuditLog.record("key_assigned", key, by: guardian.user)
    end

    def guide_changed(key:)
      key.saved_change_to_guide_calls_per_month?
    end

    def log_guide(key:, guardian:)
      AuditLog.record(
        "guide_changed",
        key,
        by: guardian.user,
        guide_calls_per_month: key.guide_calls_per_month,
      )
    end

    def arrangement_changed(key:)
      key.saved_change_to_arrangement?
    end

    def log_arrangement(key:, guardian:)
      AuditLog.record("arrangement_changed", key, by: guardian.user, arrangement: key.arrangement)
    end
  end
end
