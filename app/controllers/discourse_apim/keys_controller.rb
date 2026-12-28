# frozen_string_literal: true

module DiscourseApim
  class KeysController < BaseController
    include Hijack

    skip_before_action :check_xhr, only: :export
    before_action :find_key, only: %i[show update export cancel_replacement]
    before_action(only: :create) { limit("sign-up", 10, 1.hour) }
    before_action(only: :try) { limit("try-it", 20, 1.minute) }
    before_action(only: %i[reveal start_replacement finish_replacement]) do
      limit("show-key", 30, 10.minutes)
    end
    before_action :confirm_session, only: %i[reveal start_replacement finish_replacement]

    def index
      render_serialized(OwnerPage.new(find_owner, guardian), OwnerPageSerializer, root: false)
    end

    def create
      owner = find_owner

      Key::Create.call(service_params.deep_merge(owner:)) do
        on_success do
          page = OwnerPage.new(owner, guardian)
          render_serialized(page, OwnerPageSerializer, root: false, status: :created)
        end
        on_failed_contract { |contract| render_problem(contract) }
        on_model_not_found(:plan) { raise Discourse::NotFound }
        on_failed_policy(:can_have_key) { raise Discourse::NotFound }
        on_failed_policy(:says_what_its_for) { render_problem(:purpose_missing) }
        on_model_not_found(:key) do |model|
          raise model.exception if !model.exception.is_a?(Key::Action::FindOrCreate::Suspended)
          render_problem(:suspended, status: :forbidden)
        end
        on_failure { render json: failed_json, status: :unprocessable_entity }
      end
    end

    def show
      if !guardian.can_see_apim_dashboard? && !guardian.can_see_apim_owner?(@key.owner)
        raise Discourse::NotFound
      end

      details = KeyDetails.new(@key, params[:days].to_i.clamp(7, 366), guardian)
      render_serialized(details, KeyDetailsSerializer, root: false)
    end

    # What it's for, which customers can say for themselves
    def update
      raise Discourse::NotFound if !guardian.can_manage_apim_owner?(@key.owner)
      return render_json_error(@key) if !@key.update(details_from_params)

      render json: { key: @key.slice(:organisation, :purpose) }
    end

    def export
      if !guardian.can_see_apim_dashboard? && !guardian.can_see_apim_owner?(@key.owner)
        raise Discourse::NotFound
      end

      rows =
        @key.usages.daily.order(:starts_at).pluck(:starts_at, :success, :blocked, :failed, :other)
      header =
        %w[date successful blocked failed other_errors].map do |name|
          I18n.t("discourse_apim.csv.#{name}")
        end
      send_csv("api-usage", [header] + rows.map { |day, *counts| [day.to_date.iso8601, *counts] })
    end

    # What to send comes as text rather than as parameters, which Rails would log
    def try
      raise Discourse::InvalidParameters if request.raw_post.bytesize > TryIt::MAX_REQUEST

      wanted = JSON.parse(request.raw_post)
      raise Discourse::InvalidParameters if !wanted.is_a?(Hash)
      service_arg = service_params.deep_merge(params: { **wanted, "key_id" => params[:key_id] })

      hijack do
        Key::TryEndpoint.call(service_arg) do
          on_success { |response:| render json: response }
          on_failed_contract { |contract| render_problem(contract) }
          on_model_not_found(:key) { render json: failed_json, status: :not_found }
          on_failed_policy(:can_use_key) { render json: failed_json, status: :not_found }
          on_failed_policy(:key_is_working) { render json: failed_json, status: :forbidden }
          on_model_not_found(:operation) { render json: failed_json, status: :not_found }
          on_failed_policy(:can_try_operation) { render json: failed_json, status: :forbidden }
          on_model_not_found(:response) { |model| render_failed_call(model.exception) }
        end
      end
    rescue JSON::ParserError
      raise Discourse::InvalidParameters
    end

    def reveal
      show_secrets(Key::Reveal)
    end

    def start_replacement
      show_secrets(Key::StartReplacement)
    end

    def finish_replacement
      Key::FinishReplacement.call(service_params) do
        on_success { head :no_content }
        on_failed_contract { |contract| render_problem(contract) }
        on_model_not_found(:key) { raise Discourse::NotFound }
        on_failed_policy(:can_see_key) { raise Discourse::NotFound }
        on_failed_policy(:can_manage_key) { raise Discourse::InvalidAccess }
        on_failed_policy(:key_is_working) { raise Discourse::InvalidAccess }
        on_failed_policy(:has_new_one) { raise Discourse::InvalidParameters.new(:key_id) }
        on_exceptions(AzureApim::Error) { |error| raise error }
        on_failure { render json: failed_json, status: :unprocessable_entity }
      end
    end

    def cancel_replacement
      raise Discourse::NotFound if !guardian.can_manage_apim_owner?(@key.owner)
      @key.update!(replacing_since: nil)
      head :no_content
    end

    private

    def find_key
      @key = Key.find(params[:id])
    end

    def details_from_params
      params
        .permit(:organisation, :purpose)
        .to_h
        .transform_values { |text| text.to_s.strip.presence }
    end

    def confirm_session
      render json: { confirm_session: true } if !session_confirmed?
    end

    # The same check Discourse makes before showing security settings. People who
    # log in through another service have no password here to confirm.
    def session_confirmed?
      return true if !SiteSetting.discourse_apim_confirm_before_showing_keys
      return true if SiteSetting.enable_discourse_connect || !SiteSetting.enable_local_logins

      if defined?(::Auth::SessionConfirmation)
        session = ::Auth::SessionConfirmation
        session.fresh_login?(request, current_user) ||
          session.confirmed?(request, current_user, local_logins_available: true)
      else
        # How Discourse did it before 2026.12
        current_user.created_at > 5.minutes.ago ||
          server_session["confirmed-session-#{current_user.id}"] == "true"
      end
    end

    def show_secrets(service)
      service.call(service_params) do
        on_success do |key:, secrets:|
          response.headers["Cache-Control"] = "no-store"
          render json: {
                   current: secrets["#{key.active_slot}Key"],
                   replacement: key.replacing_since && secrets["#{key.spare_slot}Key"],
                 }
        end
        on_failed_contract { |contract| render_problem(contract) }
        on_model_not_found(:key) { raise Discourse::NotFound }
        on_failed_policy(:can_see_key) { raise Discourse::NotFound }
        on_failed_policy(:can_manage_key) { raise Discourse::InvalidAccess }
        on_failed_policy(:key_is_working) { raise Discourse::InvalidAccess }
        on_failed_policy(:has_checked) { render_problem(:check_key_first) }
        on_exceptions(AzureApim::Error) { |error| raise error }
        on_model_not_found(:secrets) { |model| raise model.exception }
        on_failure { render json: failed_json, status: :unprocessable_entity }
      end
    end

    # Errors raised in a hijacked request don't reach the handler in BaseController
    def render_failed_call(error)
      return render_problem(error.message) if error.is_a?(TryIt::Invalid)
      raise error if !error.is_a?(AzureApim::Error)
      render_azure_error(error)
    end
  end
end
