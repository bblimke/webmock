# frozen_string_literal: true

module WebMock

  class NetConnectNotAllowedError < Exception
    def initialize(request_signature)
      request_signature_snippet = RequestSignatureSnippet.new(request_signature)
      reason = if Config.instance.disallow
        "Real HTTP connections to this destination are disabled."
      else
        "Real HTTP connections are disabled."
      end
      text = [
        "#{reason} Unregistered request: #{request_signature}",
        request_signature_snippet.stubbing_instructions,
        request_signature_snippet.request_stubs,
        selenium_hint(request_signature),
        "="*60
      ].compact.map { |part| Util::MessageString.utf8(part) }.join("\n\n")
      super(text)
    end

    private

    def selenium_hint(request)
      if WebMock.show_stubbing_instructions? && !Config.instance.allow_net_connect && request.selenium_user_agent?
        "To allow real Selenium driver requests, add :selenium to the allow: option of WebMock.disable_net_connect!."
      end
    end
  end

end
