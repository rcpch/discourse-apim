# frozen_string_literal: true

module DiscourseApim
  # Something the team wants to remember about a customer, which the customer never sees. It
  # can also keep them off the list of people to contact for a while. There's one for each
  # message they've had that went to several customers, too.
  class Note < ActiveRecord::Base
    self.table_name = "discourse_apim_notes"

    MAX_LENGTH = 5000

    belongs_to :key, class_name: "DiscourseApim::Key"
    belongs_to :user, optional: true
    # The message they were sent, if that's what this is about. The text is its title.
    belongs_to :topic, optional: true

    validates :text, length: { maximum: MAX_LENGTH }
    validates :text, presence: true, if: -> { hide_until.nil? }

    before_save { self.text = KeyGuard.clean(text) if KeyGuard.on? }

    scope :of_messages, -> { where.not(topic_id: nil) }
    scope :written, -> { where(topic_id: nil) }
    scope :latest_first, -> { includes(:user).order(id: :desc) }

    # { key id => note }
    def self.latest_for(keys)
      where(key_id: keys).includes(:user).order(:id).index_by(&:key_id)
    end

    def message?
      topic_id.present?
    end

    # What's been sent stays on record
    def removable_by?(guardian)
      !message? && (user_id == guardian.user.id || guardian.can_manage_apim?)
    end
  end
end
