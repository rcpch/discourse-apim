# frozen_string_literal: true

module DiscourseApim
  # The API reference, as one person sees it
  class Reference
    MOST_TOPICS = 5

    def initialize(guardian)
      @guardian = guardian
    end

    def index
      counts = Operation.group(:api_azure_id).count

      {
        apis:
          visible
            .order(:name)
            .map do |api|
              {
                **about(api),
                summary: first_paragraph(api.description),
                endpoints: counts[api.azure_id].to_i,
                # Admins see all of them, so might not realise that others can't
                restricted: @guardian.is_admin? && listed.exclude?(api.azure_id),
              }
            end,
      }
    end

    def api(id)
      api = find_api(id)
      first = api.first_operation

      {
        **about(api),
        description: api.description,
        document_path: ("/apim/openapi.json?#{{ api: api.azure_id }.to_query}" if document?(api)),
        endpoints: api.operations.map { |operation| summary(operation) },
        first: first && details(first),
        **keys_for(api),
        assistant_address: McpTools.address_for(@guardian.user, McpTools::GetApi),
        settings: (settings(api) if @guardian.is_admin?),
      }.compact
    end

    def endpoint(api_id, id)
      api = find_api(api_id)
      operation = api.operations.find_by!(azure_id: id)

      {
        api: about(api),
        **details(operation),
        description: operation.description,
        responses: operation.responses,
        **keys_for(api),
        **discussions(operation),
        can_edit: @guardian.is_admin?,
      }
    end

    # Something to send with a new key. nil if we don't know of anything.
    def first_call(key)
      apis = Api.where(azure_id: key.api_ids).order(:name)
      api, operation = apis.lazy.map { |a| [a, a.first_operation] }.find(&:last)

      if operation
        {
          api: about(api),
          endpoint: details(operation),
          message_bus_last_id: MessageBus.last_id(key.channel),
        }
      end
    end

    # For importing into other tools, with the address people here should use
    def document(id)
      api = find_api(id)
      stored = Definition.find_by!(api_azure_id: api.azure_id)
      JSON.parse(stored.document).merge("servers" => [{ "url" => api.base_url }])
    end

    private

    def visible
      Api.visible_to(@guardian)
    end

    def find_api(id)
      visible.find_by!(azure_id: id.to_s)
    end

    def listed
      @listed ||= Api.listed.pluck(:azure_id)
    end

    # Some descriptions go on for pages
    def first_paragraph(html)
      Nokogiri::HTML5.fragment(html.to_s).at_css("p")&.text&.squish&.truncate(200, separator: " ")
    end

    def document?(api)
      Definition.exists?(api_azure_id: api.azure_id)
    end

    def about(api)
      {
        id: api.azure_id,
        name: api.name,
        path: DiscourseApim.reference_path(api.azure_id),
        base_url: api.base_url,
        key_header: api.key_header,
        version_header: api.version_header,
        version_query: api.version_query,
      }
    end

    def summary(operation)
      {
        id: operation.azure_id,
        name: (operation.name if operation.name != operation.path),
        http_method: operation.http_method,
        url_path: operation.path,
        tag: operation.tag,
        deprecated: operation.deprecated,
        path: DiscourseApim.reference_path(operation.api_azure_id, operation.azure_id),
      }.compact
    end

    # Everything needed to make a request
    def details(operation)
      {
        **summary(operation),
        wildcard: operation.wildcard?,
        parameters: operation.inputs,
        request_body: operation.request_body&.except("example", "made_up"),
        example: operation.example,
        made_up: operation.made_up?,
        customised: operation.custom_example.present?,
        try_it: operation.try_it,
      }
    end

    def keys_for(api)
      return { keys: [] } if !@guardian.authenticated?

      keys = Key.usable_by(@guardian.user).includes(:plan, :api, :user, :group)
      keys = keys.select { |key| key.api_ids.include?(api.azure_id) }

      {
        keys:
          keys.map do |key|
            { id: key.id, name: key.name, group: key.group && DiscourseApim.owner_name(key.group) }
          end,
        sign_up_path:
          (DiscourseApim.owner_path(@guardian.user) if keys.empty? && self_service?(api)),
      }
    end

    def self_service?(api)
      Plan.offered.where(self_service: true).any? { |plan| plan.api_ids.include?(api.azure_id) }
    end

    # What people here have said about an endpoint, going by its address up to the first
    # parameter
    def discussions(operation)
      address = operation.path[/\A[^{*]+/].to_s
      return { topics: [] } if address.length < 3 || !@guardian.can_search?

      term = "\"#{address}\""
      found = Search.execute("#{term} order:latest", guardian: @guardian, type_filter: "topic")

      {
        topics:
          found
            .posts
            .map(&:topic)
            .uniq
            .first(MOST_TOPICS)
            .map do |topic|
              {
                title: topic.title,
                path: topic.relative_url,
                replies: topic.posts_count - 1,
                active_at: topic.bumped_at,
              }
            end,
        search_path: "/search?#{{ q: term }.to_query}",
      }
    end

    def settings(api)
      {
        listed: api.listed,
        on_offer: Api.on_offer.include?(api.azure_id),
        first_endpoint: api.first_operation_azure_id,
      }
    end
  end
end
