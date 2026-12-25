# frozen_string_literal: true

module DiscourseApim
  # Where customers who don't have their keys here say whether they still need them. The link is
  # in an email, and they don't have to log in. Opening it never changes anything, as mail
  # scanners open links too.
  class UnusedKeysController < ::ApplicationController
    requires_plugin PLUGIN_NAME
    layout "no_ember"

    skip_before_action :check_xhr,
                       :preload_json,
                       :redirect_to_login_if_required,
                       :redirect_to_profile_if_required

    before_action :limit_updates, only: :update
    before_action { response.headers["Referrer-Policy"] = "no-referrer" }

    def show
      show_keys
    end

    def update
      service = params.require(:needed) == "false" ? Key::Retire : Key::Keep
      service.call(params: params.permit(:key_id, :token).to_h, guardian: Guardian.new) do
        on_success { show_keys(saved: true) }
        on_exceptions(AzureApim::Error) do |error|
          Rails.logger.error("discourse-apim: #{error.message}")
          show_keys(status: :bad_gateway)
        end
        # Such as if a colleague has already answered. The page says how it is now.
        on_failure { show_keys }
      end
    end

    private

    def limit_updates
      RateLimiter.new(nil, "apim-unused-keys-#{request.ip}", 20, 1.minute).performed!
    end

    def show_keys(saved: false, status: :ok)
      @saved = saved
      @failed = status != :ok
      @idle_checks =
        IdleCheck.where(token: params[:token].to_s).includes(:notice, key: :plan).order(:id)
      raise Discourse::NotFound if @idle_checks.empty? || !DiscourseApim.configured?

      render :show, status:
    end
  end
end
