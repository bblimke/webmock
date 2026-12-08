module EMHttpRequestSpecHelper

  def failed
    EventMachine.stop
    fail
  end

  def http_request(method, uri, options = {}, &block)
    @http = nil
    head = options[:headers] || {}
    if options[:basic_auth]
      head.merge!('authorization' => options[:basic_auth])
    end
    response = nil
    error = nil
    error_set = false
    uri = Addressable::URI.heuristic_parse(uri)
    EventMachine.run {
      request = EventMachine::HttpRequest.new("#{uri.normalize.to_s}", ssl: {verify_peer: false})
      http = request.send(method, {
        timeout: 30,
        body: options[:body],
        file: options[:file],
        query: options[:query],
        head: head,
        compressed: false
      }, &block)
      http.errback {
        error_set = true
        error = if http.respond_to?(:errors)
          http.errors
        else
          http.error
        end
        failed
      }
      http.callback {
        response = OpenStruct.new({
          body: http.response,
          headers: WebMock::Util::Headers.normalize_headers(extract_response_headers(http)),
          message: http.response_header.http_reason,
          status: http.response_header.status.to_s
        })
        EventMachine.stop
      }
      @http = http
    }
    raise error.to_s if error_set
    response
  end

  def client_timeout_exception_class
    RuntimeError # 'Errno::ETIMEDOUT'
  end

  def connection_refused_exception_class
    RuntimeError
  end

  def connection_error_class
  end

  def http_library
    :em_http_request
  end

  private

  def extract_response_headers(http)
    header = http.response_header
    return {} unless header
    fields = header.respond_to?(:raw) ? header.raw : header.transform_keys { |key| key.tr('_', '-') }
    fields.transform_values { |value| value.is_a?(Array) ? value.join(", ") : value }
  end

end
