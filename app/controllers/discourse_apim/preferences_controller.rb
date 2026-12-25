# frozen_string_literal: true

module DiscourseApim
  # Lets people change their emails from a link in one, without logging in.
  # Opening the link never changes anything, as mail scanners open links too.
  class PreferencesController < ::ApplicationController
    requires_plugin PLUGIN_NAME
    layout "no_ember"

    skip_before_action :check_xhr,
                       :preload_json,
                       :redirect_to_login_if_required,
                       :redirect_to_profile_if_required
    skip_before_action :verify_authenticity_token, only: :update, if: :one_click?

    before_action :find_recipient
    before_action :limit_updates, only: :update
    before_action { response.headers["Referrer-Policy"] = "no-referrer" }

    def show
      wanted = params[:frequency]
      @selected = @recipient.choices.include?(wanted) ? wanted : @recipient.current_choice
    end

    def update
      if one_click?
        @recipient.frequency = "never"
        @recipient.go_live_until = nil
      elsif Recipient::FREQUENCIES.include?(params[:frequency])
        @recipient.frequency = params[:frequency]
        @recipient.go_live_until = nil if params[:frequency] == "never"
      end

      @recipient.confirmed_at ||= Time.now if @recipient.mailbox? && !one_click?
      @recipient.save!
      @saved = true
      @selected = @recipient.current_choice
      render :show
    end

    private

    def limit_updates
      RateLimiter.new(nil, "apim-preferences-#{request.ip}", 20, 1.minute).performed!
    end

    def one_click?
      params["List-Unsubscribe"] == "One-Click"
    end

    def find_recipient
      @recipient = Recipient.find_by(token: params[:token].to_s)
      raise Discourse::NotFound if !@recipient&.owner && !@recipient&.team?
    end
  end
end
