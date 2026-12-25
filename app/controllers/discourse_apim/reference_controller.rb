# frozen_string_literal: true

module DiscourseApim
  # Can be open to people who aren't logged in, depending on the settings
  class ReferenceController < BaseController
    skip_before_action :ensure_logged_in, only: %i[page show document]
    skip_before_action :check_xhr, only: %i[page document]

    def page
      raise Discourse::NotFound if !Api.visible_to(guardian).exists?
      render "default/empty"
    end

    def show
      reference = Reference.new(guardian)

      if params[:endpoint].present?
        page = reference.endpoint(params[:api], params[:endpoint])
        render_serialized(page, EndpointPageSerializer, root: false)
      elsif params[:api].present?
        render_serialized(reference.api(params[:api]), ApiPageSerializer, root: false)
      else
        render_serialized(reference, ReferenceSerializer, root: false)
      end
    end

    def document
      render json: JSON.pretty_generate(Reference.new(guardian).document(params.require(:api)))
    end

    def update
      service = params[:endpoint].present? ? Operation::Update : Api::Update

      service.call(service_params) do
        on_success { show }
        on_failed_contract { |contract| render_problem(contract) }
        on_failed_policy(:can_change_reference) { raise Discourse::InvalidAccess }
        on_model_not_found(:api) { raise Discourse::NotFound }
        on_model_not_found(:operation) { raise Discourse::NotFound }
        on_failure { render json: failed_json, status: :unprocessable_entity }
      end
    end
  end
end
