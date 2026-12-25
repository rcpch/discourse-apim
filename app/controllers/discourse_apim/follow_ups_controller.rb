# frozen_string_literal: true

module DiscourseApim
  # Who to contact, for anyone who can see the dashboard. Nothing here changes what customers
  # can do or see, so all of them can keep notes.
  class FollowUpsController < BaseController
    skip_before_action :check_xhr, only: :page
    before_action :ensure_can_see_dashboard
    before_action :find_key, only: %i[restore remove_note]

    def page
      render "default/empty"
    end

    def index
      render_serialized(FollowUps.new(guardian), FollowUpsSerializer, root: false)
    end

    # Puts someone back on the list
    def restore
      @key.update!(follow_up_after: nil)
      render_serialized(FollowUps.new(guardian), FollowUpsSerializer, root: false)
    end

    def add_note
      Key::AddNote.call(service_params) do
        on_success { |key:| render_notes(key, status: :created) }
        on_failed_contract { |contract| render_problem(contract) }
        on_failed_policy(:can_see_dashboard) { raise Discourse::NotFound }
        on_model_not_found(:key) { raise Discourse::NotFound }
        on_model_errors(:note) { |note| render_problem(note) }
        on_failure { render json: failed_json, status: :unprocessable_entity }
      end
    end

    def remove_note
      note = @key.notes.find(params[:note_id])
      raise Discourse::InvalidAccess if !note.removable_by?(guardian)

      note.destroy!
      render_notes(@key)
    end

    private

    def render_notes(key, status: :ok)
      render json: { notes: serialize_data(key.notes.latest_first, NoteSerializer) }, status:
    end

    def find_key
      @key = Key.find(params[:id])
    end
  end
end
