# frozen_string_literal: true

module WebMock

  class NetConnectNotAllowedError < Exception
    def initialize(request_signature, context = nil)
      request_signature_snippet = RequestSignatureSnippet.new(request_signature)
      reason = if Config.instance.disallow
        "Real HTTP connections to this destination are disabled."
      else
        "Real HTTP connections are disabled."
      end
      text = [
        "#{reason} Unregistered request: #{request_signature}",
        context,
        request_signature_snippet.selenium_hint,
        request_signature_snippet.stubbing_instructions,
        request_signature_snippet.request_stubs,
        "="*60
      ].compact.map { |part| Util::MessageString.utf8(part) }.join("\n\n")
      super(text)
    end
  end

end
