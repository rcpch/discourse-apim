# frozen_string_literal: true

module DiscourseApim
  # Can be open to people who aren't logged in, depending on the settings
  class ReferenceController < BaseController
    skip_before_action :ensure_logged_in, only: %i[page show document]
    skip_before_action :check_xhr, only: %i[page document]
    before_action :ensure_admin, only: :update

    def page
      raise Discourse::NotFound if !Api.visible_to(guardian).exists?
      render "default/empty"
    end

    def show
      reference = Reference.new(guardian)

      render json:
               if params[:endpoint].present?
                 reference.endpoint(params[:api], params[:endpoint])
               elsif params[:api].present?
                 reference.api(params[:api])
               else
                 reference.index
               end
    end

    def document
      render json: JSON.pretty_generate(Reference.new(guardian).document(params.require(:api)))
    end

    def update
      api = Api.find_by!(azure_id: params.require(:api))
      record = api
      record = api.operations.find_by!(azure_id: params[:endpoint]) if params[:endpoint].present?

      record.update!(record == api ? api_changes : endpoint_changes)
      StaffActionLogger.new(current_user).log_custom(
        "apim_reference_changed",
        { api: api.name, endpoint: record.try(:label) }.compact,
      )

      show
    end

    private

    def api_changes
      changes = params.permit(:listed, :first_endpoint)
      {
        # Blank goes back to following the plans on offer
        listed: changes[:listed].presence,
        first_operation_azure_id: changes[:first_endpoint].presence,
      }
    end

    def endpoint_changes
      changes = {}
      changes[:try_it] = params[:try_it] if params.key?(:try_it)
      changes[:custom_example] = parse_example if params.key?(:example)
      changes
    end

    # Blank goes back to the one from the definition
    def parse_example
      return if params[:example].blank?
      JSON.parse(params[:example]).slice("parameters", "body")
    rescue JSON::ParserError
      raise Discourse::InvalidParameters.new(:example)
    end
  end
end
