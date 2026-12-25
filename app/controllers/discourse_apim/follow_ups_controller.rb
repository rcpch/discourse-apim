# frozen_string_literal: true

module DiscourseApim
  # Who to contact, for anyone who can see the dashboard. Nothing here changes what customers
  # can do or see, so all of them can keep notes.
  class FollowUpsController < BaseController
    HIDE_FOR = { "month" => 1.month, "quarter" => 3.months, "year" => 1.year }

    skip_before_action :check_xhr, only: :page
    before_action :ensure_can_see_dashboard
    before_action :find_key, except: %i[page index]

    def page
      render "default/empty"
    end

    def index
      render json: FollowUps.new(guardian)
    end

    # Puts someone back on the list
    def restore
      @key.update!(follow_up_after: nil)
      render json: FollowUps.new(guardian)
    end

    def add_note
      wait = HIDE_FOR[params[:hide_for]]
      hide_until = TimeWindows.today + wait if wait
      note = @key.notes.new(user: current_user, text: params[:text].to_s.strip, hide_until:)
      return render_json_error(note) if !note.save

      @key.update!(follow_up_after: hide_until) if hide_until
      render_notes(status: :created)
    end

    def remove_note
      note = @key.notes.find(params[:note_id])
      raise Discourse::InvalidAccess if !note.removable_by?(guardian)

      note.destroy!
      render_notes
    end

    private

    def render_notes(status: :ok)
      render json: { notes: serialize_data(@key.notes.latest_first, NoteSerializer) }, status:
    end

    def find_key
      @key = Key.find(params[:id])
    end
  end
end
