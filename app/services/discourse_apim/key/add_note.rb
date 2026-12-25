# frozen_string_literal: true

module DiscourseApim
  # Keeps a note about a customer, and can take them off the list of people to contact for a
  # while. Nothing here changes what customers can do or see, so everyone who can see the
  # dashboard can do it.
  class Key::AddNote
    include Service::Base

    HIDE_FOR = { "month" => 1.month, "quarter" => 3.months, "year" => 1.year }

    params do
      attribute :key_id, :integer
      attribute :text, :string
      attribute :hide_for, :string

      before_validation { self.text = text.to_s.strip }

      validates :key_id, presence: true
      validates :hide_for, inclusion: { in: HIDE_FOR.keys }, allow_blank: true

      def hide_until
        TimeWindows.today + HIDE_FOR[hide_for] if hide_for.present?
      end
    end

    policy :can_see_dashboard
    model :key

    transaction do
      model :note, :create_note
      only_if(:hiding) { step :take_off_list }
    end

    private

    def can_see_dashboard(guardian:)
      guardian.can_see_apim_dashboard?
    end

    def fetch_key(params:)
      Key.find_by(id: params.key_id)
    end

    def create_note(key:, params:, guardian:)
      key.notes.create(user: guardian.user, text: params.text, hide_until: params.hide_until)
    end

    def hiding(note:)
      note.hide_until.present?
    end

    def take_off_list(key:, note:)
      key.update!(follow_up_after: note.hide_until)
    end
  end
end
