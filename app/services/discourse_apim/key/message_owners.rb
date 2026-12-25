# frozen_string_literal: true

module DiscourseApim
  # Sends customers a message each, so that none of them can see who else has had one
  class Key::MessageOwners
    include Service::Base

    params do
      attribute :key_ids, :array
      attribute :title, :string
      attribute :message, :string

      validates :key_ids, :title, :message, presence: true
    end

    policy :can_message_customers
    model :addressees
    policy :message_is_acceptable, class_name: Key::Policy::MessageIsAcceptable
    step :send_messages
    step :log

    private

    def can_message_customers(guardian:)
      guardian.can_message_apim_customers?
    end

    # Leaves out anyone who can't be messaged any more
    def fetch_addressees(params:, guardian:)
      ContactList.new(params.key_ids, guardian).addressees
    end

    def send_messages(addressees:, params:, guardian:)
      addressees.each do |addressee|
        Jobs.enqueue(
          Jobs::DiscourseApim::MessageCustomer,
          user_id: guardian.user.id,
          key_ids: addressee.keys.map(&:id),
          title: params.title,
          message: params.message,
        )
      end
    end

    def log(addressees:, params:, guardian:)
      StaffActionLogger.new(guardian.user).log_custom(
        "apim_customers_messaged",
        title: params.title,
        customers: addressees.size,
      )
    end
  end
end
