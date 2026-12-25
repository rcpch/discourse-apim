# frozen_string_literal: true

module Jobs
  module DiscourseApim
    # Sends one customer their own copy of a message, so that if it fails, only theirs is tried again
    class MessageCustomer < ::Jobs::Base
      def execute(args)
        sender = User.find_by(id: args[:user_id])
        return if !sender

        ::DiscourseApim::ContactList
          .new(args[:key_ids], sender.guardian)
          .addressees
          .each { |addressee| message(addressee, sender, args) }
      end

      private

      # Together, so that trying again can't send them another
      def message(addressee, sender, args)
        ActiveRecord::Base.transaction do
          draft = addressee.compose(title: args[:title], message: args[:message], from: sender)
          topic = draft.create!.topic
          addressee.keys.each { |key| key.notes.create!(user: sender, topic:, text: topic.title) }
        end
      end
    end
  end
end
