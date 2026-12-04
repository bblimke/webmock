# frozen_string_literal: true

require "hashdiff"
require "pp"
require "stringio"
require_relative "text_body_diff"

module WebMock
  class RequestBodyDiff

    def initialize(request_signature, request_stub)
      @request_signature = request_signature
      @request_stub      = request_stub
    end

    def formatted
      diff = body_diff
      unless diff.empty?
        # StringIO transcodes mixed encodings written by pretty_print.
        return "Body diff:\n #{PP.pp(diff, StringIO.new(+"")).string}"
      end

      return unless String === request_stub_body && !request_signature.json_headers?
      type = Util::ContentType.media_type(request_signature.content_type)
      return unless type.empty? || type.start_with?("text/") ||
        Util::ContentType.body_format(type) == :xml

      text = TextBodyDiff.between(request_stub_body, actual_body)
      "Body diff (- expected, + actual):\n#{text}" if text
    end

    def body_diff
      return {} unless request_signature_diffable? && request_stub_diffable?

      Hashdiff.diff(request_signature_body_hash, request_stub_body_hash) do |_path, actual, expected|
        # A regexp that matches the request's value is not a difference.
        # Anything else, including matchers and lambdas, which building a
        # message must not run, is left to Hashdiff by returning nil.
        begin
          true if expected.is_a?(Regexp) && actual.is_a?(String) && expected.match?(actual)
        rescue EncodingError
          # A regexp and a value in incompatible encodings don't match.
          nil
        end
      end
    end

    attr_reader :request_signature, :request_stub
    private :request_signature, :request_stub

    private

    def request_signature_diffable?
      request_signature.json_headers? && request_signature_parseable_json?
    end

    def request_stub_diffable?
      request_stub_body.is_a?(Hash) || request_stub_parseable_json?
    end

    # Bodies are read as WebMock reads them for matching.
    def request_signature_body_hash
      WebMock::Util::Parsers::JSON.parse(actual_body)
    end

    def request_stub_body_hash
      return request_stub_body if request_stub_body.is_a?(Hash)

      WebMock::Util::Parsers::JSON.parse(request_stub_body)
    end

    def request_stub_body
      pattern = RequestPattern === request_stub ? request_stub : request_stub.request_pattern
      pattern&.body_pattern&.pattern
    end

    def actual_body
      request_signature.serialized_body || request_signature.body
    end

    def request_signature_parseable_json?
      parseable_json?(actual_body)
    end

    def request_stub_parseable_json?
      parseable_json?(request_stub_body)
    end

    def parseable_json?(body_pattern)
      return false unless body_pattern.is_a?(String)

      WebMock::Util::Parsers::JSON.parse(body_pattern)
      true
    rescue WebMock::Util::Parsers::ParseError
      false
    end
  end
end
