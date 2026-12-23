# frozen_string_literal: true

module DiscourseApim
  # Makes a real call from a reference page, with someone's own key. We ask people not to
  # enter anyone's details, but some will, so don't store or log anything from here.
  class TryIt
    class Invalid < StandardError
    end

    OPEN_TIMEOUT = 5
    TIMEOUT = 20
    MAX_REQUEST = 100.kilobytes
    MAX_RESPONSE = 200.kilobytes
    TEXT = /json|text|xml|javascript|yaml|csv|urlencoded/i

    NO_ANSWER = [
      Timeout::Error,
      SystemCallError,
      SocketError,
      IOError,
      OpenSSL::SSL::SSLError,
      Net::HTTPBadResponse,
      Net::HTTPHeaderSyntaxError,
      Net::ProtocolError,
    ]

    def initialize(key, operation, parameters: nil, body: nil)
      @key = key
      @operation = operation
      @api = operation.api
      @values = (parameters || {}).transform_values(&:to_s)
      @body = body.presence if operation.request_body
    end

    def run
      uri = address
      request = build(uri)
      started = now
      response = send_request(uri, request)

      { **response, milliseconds: ((now - started) * 1000).round, **explain(response[:status]) }
    end

    private

    def now
      Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end

    def address
      path = @operation.path.gsub(/\{([^}]+)\}/) { ERB::Util.url_encode(path_value($1)) }
      query =
        in_the("query").filter_map do |parameter|
          [parameter["name"], value(parameter)] if value(parameter)
        end
      query = [@api.version_query, URI.encode_www_form(query)].compact_blank.join("&")

      URI.parse([@api.base_url + path, query.presence].compact.join("?"))
    end

    # Anything that would lead to a different endpoint isn't a value for this one
    def path_value(name)
      parameter = in_the("path").find { |candidate| candidate["name"] == name }
      value = value(parameter || { "name" => name, "required" => true })
      if %w[. ..].include?(value)
        raise Invalid, I18n.t("discourse_apim.try_it.bad_value", name: name)
      end
      value
    end

    def in_the(place)
      @operation.inputs.select { |parameter| parameter["in"] == place }
    end

    def value(parameter)
      value = @values[parameter["name"]].presence
      if !value && parameter["required"]
        raise Invalid, I18n.t("discourse_apim.try_it.missing", name: parameter["name"])
      end
      value
    end

    def build(uri)
      headers = { "User-Agent" => "discourse-apim" }
      in_the("header").each do |parameter|
        headers[parameter["name"]] = value(parameter) if value(parameter)
      end
      headers["Content-Type"] = @operation.request_body["content_type"] if @body
      headers.store(*@api.version_header.split(": ", 2)) if @api.version_header
      headers[@api.key_header] = secret if @api.key_header

      method = @operation.http_method
      # Azure won't take these without one, even if there's nothing to send
      headers["Content-Length"] = "0" if !@body && %w[POST PUT PATCH].include?(method)
      Net::HTTPGenericRequest
        .new(method, @body.present?, method != "HEAD", uri, headers)
        .tap { |request| request.body = @body if @body }
    rescue ArgumentError
      # Headers can't have line breaks in them
      raise Invalid, I18n.t("discourse_apim.try_it.bad_header")
    end

    def secret
      @secret ||= AzureAPIM.instance.show_api_keys(sid: @key.azure_id)["#{@key.active_slot}Key"]
    end

    def send_request(uri, request)
      result = {}
      deadline = now + TIMEOUT

      # Leaves as soon as there's enough to show
      catch(:enough) do
        Net::HTTP.start(
          uri.host,
          uri.port,
          use_ssl: uri.scheme == "https",
          open_timeout: OPEN_TIMEOUT,
          read_timeout: TIMEOUT,
          # Trying again by itself would use up two of their calls
          max_retries: 0,
        ) do |http|
          http.request(request) do |response|
            result.merge!(status: response.code.to_i, content_type: response.content_type)
            read(response, result, deadline)
          end
        end
      end

      present(result)
    rescue *NO_ANSWER => e
      raise Invalid, I18n.t("discourse_apim.try_it.no_answer", error: e.class.name.demodulize)
    end

    def read(response, result, deadline)
      result[:body] = +""

      response.read_body do |chunk|
        result[:body] << chunk
        if result[:body].bytesize > MAX_RESPONSE || now > deadline
          result[:cut_short] = true
          throw :enough
        end
      end
    end

    def present(result)
      body = result.delete(:body).to_s
      return { **result, bytes: body.bytesize } if body.present? && !readable?(result, body)

      body = body.byteslice(0, MAX_RESPONSE).force_encoding(Encoding::UTF_8).scrub
      # Some APIs, such as ones for testing, send back whatever they're sent
      body = body.gsub(@secret, "YOUR_KEY") if @secret.present?
      { **result, body: tidy(body) }
    end

    def readable?(result, body)
      result[:content_type].to_s.match?(TEXT) ||
        body.dup.force_encoding(Encoding::UTF_8).valid_encoding?
    end

    def tidy(body)
      JSON.pretty_generate(JSON.parse(body))
    rescue JSON::ParserError
      body
    end

    # The same advice as people get about calls they've made themselves
    def explain(status)
      return {} if status < 400
      cause = CallError.cause(status, "")
      {
        title: I18n.t("discourse_apim.causes.#{cause}.title"),
        advice: I18n.t("discourse_apim.causes.#{cause}.advice"),
      }
    end
  end
end
