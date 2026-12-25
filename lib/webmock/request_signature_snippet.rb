# frozen_string_literal: true

module WebMock
  class RequestSignatureSnippet

    attr_reader :request_signature, :request_stub

    def initialize(request_signature)
      @request_signature = request_signature
      @request_stub = RequestStub.from_request_signature(signature_for_snippet(request_signature))
    end

    # Headers that change with the client version or platform. A stub copied
    # with them breaks when the client is upgraded or runs on another machine.
    SNIPPET_OMITTED_HEADERS = %w[User-Agent].freeze

    def stubbing_instructions
      return unless WebMock.show_stubbing_instructions?

      "You can stub this request with the following snippet:\n\n" +
        WebMock::StubRequestSnippet.new(request_stub).to_s
    end

    def request_stubs
      stubs = WebMock::StubRegistry.instance.request_stubs
      return if stubs.empty?

      text = "registered request stubs:\n".dup
      stubs.each do |stub|
        text << "\n#{WebMock::Util::MessageString.utf8(WebMock::StubRequestSnippet.new(stub).to_s(false))}"
        if WebMock.show_body_diff?
          add_body_diff(stub, text)
          add_json_body_hint(stub, text)
        end
        add_trailing_slash_hint(stub, text)
      end
      add_invalid_json_hint(stubs, text) if WebMock.show_body_diff?
      text
    end

    def selenium_hint
      return unless WebMock.show_stubbing_instructions? && !Config.instance.allow_net_connect
      return unless request_signature.respond_to?(:selenium_user_agent?) && request_signature.selenium_user_agent?
      return if Array(Config.instance.allow).flatten.include?(:selenium)

      "Hint: to allow real Selenium driver requests, include :selenium in your allow list, e.g. WebMock.disable_net_connect!(allow: :selenium)"
    end

    private

    def signature_for_snippet(request_signature)
      headers = request_signature.headers
      form_type = request_signature.multipart_form_content_type if request_signature.respond_to?(:multipart_form_content_type)
      return request_signature unless form_type || headers && (headers.keys & SNIPPET_OMITTED_HEADERS).any?

      headers = headers.reject { |name, _| SNIPPET_OMITTED_HEADERS.include?(name) }
      # The next set_form upload can have a different boundary.
      headers['Content-Type'] = form_type if form_type

      # A new signature rather than a copy, which would copy the body, and
      # some bodies, such as Curb's Curl::PostField, can't be copied.
      RequestSignature.new(request_signature.method, request_signature.uri,
        body: form_type ? nil : request_signature.body, headers: headers,
        proxy: request_signature.respond_to?(:proxy) ? request_signature.proxy : nil)
    end

    def add_body_diff(stub, text)
      pattern = stub.request_pattern
      return unless RequestPattern === pattern && pattern.body_pattern && pattern.matches_endpoint_for_diff?(request_signature)
      diff = RequestBodyDiff.new(request_signature, stub).formatted
      text << "\n\n#{diff}" if diff
    rescue StandardError
      # Formatting an optional diff must not replace the request failure.
      nil
    end

    def add_json_body_hint(stub, text)
      return unless JsonBodyHint.applies?(stub.request_pattern, request_signature)

      text << "\n\n#{JsonBodyHint::STUB_HINT}\n"
    end

    # Once after the stubs, since it is about the request rather than a stub.
    def add_invalid_json_hint(stubs, text)
      hint = JsonBodyHint.invalid_json_hint(stubs, request_signature, :stub)
      text << "\n\n#{hint}\n" if hint
    end

    def add_trailing_slash_hint(stub, text)
      difference = TrailingSlashHint.difference(stub.request_pattern, request_signature)
      text << "\n\n#{TrailingSlashHint::STUB_HINTS[difference]}\n" if difference
    end

  end
end
