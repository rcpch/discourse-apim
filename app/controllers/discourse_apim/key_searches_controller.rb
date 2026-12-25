# frozen_string_literal: true

module DiscourseApim
  # Your team looking for whose key they have
  class KeySearchesController < BaseController
    before_action :ensure_can_see_dashboard
    before_action :limit_searches

    # The key arrives as "password", because Discourse's error log keeps everything else that a
    # request was sent
    def create
      # From before it starts checking them all, so that nobody misses hearing that it's finished
      message_bus_last_id = MessageBus.last_id(Fingerprints::CHANNEL)

      Key::Identify.call(params: { api_key: params[:password] }, guardian:) do
        on_success do |key:, status:|
          render json: { status:, key_id: key&.id, customer: key&.customer, message_bus_last_id: }
        end
        on_failed_contract { |contract| render_json_error(contract) }
        on_failed_policy(:can_see_dashboard) { raise Discourse::NotFound }
      end
    end

    private

    # Each one asks Azure
    def limit_searches
      RateLimiter.new(current_user, "apim-key-search", 20, 1.minute).performed!
    end
  end
end
