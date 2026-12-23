# frozen_string_literal: true

module DiscourseApim
  # Something the team wants to remember about a customer, which the customer never sees. It
  # can also keep them off the list of people to contact for a while.
  class Note < ActiveRecord::Base
    self.table_name = "discourse_apim_notes"

    MAX_LENGTH = 5000

    belongs_to :key, class_name: "DiscourseApim::Key"
    belongs_to :user, optional: true

    validates :text, length: { maximum: MAX_LENGTH }
    validates :text, presence: true, if: -> { hide_until.nil? }

    before_save { self.text = KeyGuard.clean(text) if KeyGuard.on? }

    # Latest first
    def self.for_staff(key, guardian)
      where(key: key)
        .includes(:user)
        .order(id: :desc)
        .map { |note| note.as_json.merge(can_remove: note.removable_by?(guardian)) }
    end

    def removable_by?(guardian)
      user_id == guardian.user.id || guardian.can_manage_apim?
    end

    def as_json(*)
      { id:, text:, hide_until:, created_at:, username: user&.username }
    end
  end
end
