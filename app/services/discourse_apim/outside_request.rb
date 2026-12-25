# frozen_string_literal: true

module DiscourseApim
  # Discourse's client won't connect to a private address, unless it's in allowed_internal_hosts,
  # but leaves us to check the rest of where a request is going
  module OutsideRequest
    # What can go wrong before there's an answer
    ERRORS = [
      SystemCallError,
      SocketError,
      IOError,
      Timeout::Error,
      OpenSSL::SSL::SSLError,
      Net::HTTPBadResponse,
      Net::HTTPHeaderSyntaxError,
      Net::ProtocolError,
      Zlib::Error,
    ]

    # timeout is for the whole request, in seconds. Discourse never waits more than five while
    # somebody's page is loading, whatever we ask for.
    def self.start(url, timeout:, **options, &)
      if !FinalDestination.new(url.to_s).validate_uri
        raise FinalDestination::SSRFError, "#{url.host} can't be used"
      end

      FinalDestination::HTTP.start(
        url.host,
        url.port,
        use_ssl: url.scheme == "https",
        open_timeout: 5,
        read_timeout: timeout,
        total_timeout: timeout,
        # Discourse's newer versions never do, and it could make a change or use up a call twice
        max_retries: 0,
        **options,
        &
      )
    end
  end
end
