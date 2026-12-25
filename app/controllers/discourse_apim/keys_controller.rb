# frozen_string_literal: true

module DiscourseApim
  class KeysController < BaseController
    include Hijack

    skip_before_action :check_xhr, only: :export
    before_action :find_key, except: %i[index create]
    before_action(only: :create) { limit("sign-up", 10, 1.hour) }
    before_action(only: :try) { limit("try-it", 20, 1.minute) }
    before_action(only: %i[reveal start_replacement finish_replacement]) do
      limit("show-key", 30, 10.minutes)
    end

    def index
      render json: OwnerPage.new(find_owner, guardian)
    end

    def create
      owner = find_owner
      plan = Plan.offered.find_by(azure_id: params.require(:plan))
      # Plans that need approval are for admins to give to groups
      allowed =
        owner.is_a?(Group) ? guardian.is_admin? : plan&.self_service && owner == current_user
      raise Discourse::NotFound if !plan || !allowed

      details = details_from_params
      return render_json_error(I18n.t("discourse_apim.errors.purpose_missing")) if ask?(details)
      # Before there's a key in Azure
      checked = Key.new(details)
      return render_json_error(checked) if checked.invalid?

      key = SignUp.new(owner, plan, details).run
      audit("key_created", key, plan: plan.name)
      TeamNotice.tell("created_by", key, by: current_user)

      render json: OwnerPage.new(owner, guardian), status: :created
    rescue SignUp::Suspended
      render_json_error(I18n.t("discourse_apim.errors.suspended"), status: 403)
    end

    def show
      if !guardian.can_see_apim_dashboard? && !guardian.can_see_apim_owner?(@key.owner)
        raise Discourse::NotFound
      end

      from = (params[:days].to_i.clamp(7, 366) - 1).days.ago
      problems = ErrorSummary.new(guardian, from)
      details = {
        days: DailyUsage.new(@key).since(from),
        years:
          serialize_data(YearlyUsage.new([@key]).for(@key), YearlyUsageSerializer, root: false),
        endpoints: EndpointSummary.new(guardian, from).by_key([@key])[@key.id] || [],
        problems: problems.by_key([@key])[@key.id] || [],
        problems_known_from: problems.known_from,
      }

      if guardian.can_see_apim_dashboard?
        details[:notes] = serialize_data(@key.notes.latest_first, NoteSerializer)
        details[:can_message] = @key.owner.present? &&
          guardian.can_send_private_message?(@key.owner)
        details[:write_to] = EmailDomains.new.contact_for(@key)
        details[:invitation] = invitation if guardian.can_invite_apim_owner?
      end
      render json: details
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
      raise Discourse::NotFound if !guardian.can_reveal_apim_key?(@key)
      raise Discourse::InvalidAccess if !@key.active?
      raise Discourse::InvalidParameters if request.raw_post.bytesize > TryIt::MAX_REQUEST

      wanted = JSON.parse(request.raw_post)
      operation = Operation.find_by!(api_azure_id: wanted["api"], azure_id: wanted["endpoint"])
      raise Discourse::NotFound if !@key.api_ids.include?(operation.api_azure_id)
      raise Discourse::InvalidAccess if !operation.try_it && !guardian.is_admin?

      try_it = TryIt.new(@key, operation, parameters: wanted["parameters"], body: wanted["body"])
      hijack do
        render json: try_it.run
      rescue TryIt::Invalid => e
        render_json_error(e.message)
      rescue AzureApim::Error => e
        Rails.logger.error("discourse-apim: #{e.message}")
        render_json_error(I18n.t("discourse_apim.errors.azure"), status: 502)
      end
    rescue JSON::ParserError
      raise Discourse::InvalidParameters
    end

    def reveal
      return if !confirmed?
      show_secrets("key_shown")
    end

    # Hands out the spare key. Both work until the old one is turned off.
    def start_replacement
      return if !confirmed?(manage: true)

      @key.update!(replacing_since: Time.now) if !@key.replacing_since
      show_secrets("key_replacement_started")
    end

    def finish_replacement
      return if !confirmed?(manage: true)
      raise Discourse::InvalidParameters.new(:id) if !@key.replacing_since

      old = @key.active_slot
      AzureApim.instance.replace_key(sid: @key.azure_id, slot: old)
      @key.finish_replacing
      audit("key_replaced", @key, turned_off: old)
      TeamNotice.tell("replaced_by", @key, by: current_user)

      head :no_content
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

    # For your team to start from, in the language the rest of the email will be in
    def invitation
      {
        email: @key.invited_email || EmailDomains.new.contact_for(@key),
        message:
          I18n.t("discourse_apim.invitation", locale: SiteSetting.default_locale, name: @key.name),
      }
    end

    def details_from_params
      params
        .permit(:organisation, :purpose)
        .to_h
        .transform_values { |text| text.to_s.strip.presence }
    end

    # Only of people getting their own. An admin who's giving a group one can add it later.
    def ask?(details)
      SiteSetting.discourse_apim_ask_purpose && params[:group_name].blank? &&
        details.values_at(:organisation, :purpose).any?(&:blank?)
    end

    def confirmed?(manage: false)
      raise Discourse::NotFound if !guardian.can_reveal_apim_key?(@key)
      raise Discourse::InvalidAccess if manage && !guardian.can_manage_apim_owner?(@key.owner)
      raise Discourse::InvalidAccess if !@key.active?

      return true if session_confirmed?
      render json: { confirm_session: true }
      false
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

    def show_secrets(action)
      secrets = AzureApim.instance.show_api_keys(sid: @key.azure_id)
      @key.remember(secrets)
      audit(action, @key)

      response.headers["Cache-Control"] = "no-store"
      render json: {
               current: secrets["#{@key.active_slot}Key"],
               replacement: @key.replacing_since && secrets["#{@key.spare_slot}Key"],
             }
    end
  end
end
