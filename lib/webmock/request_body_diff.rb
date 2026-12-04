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

    # Assertions otherwise show the request history. Only replace it when the
    # expected body describes literal data and comparing it is cheap.
    def formatted_for_expectation
      return formatted unless request_signature.json_headers?
      expected = request_stub_body
      return if Hash === expected && expected.empty? # matches any JSON object
      return unless small_json_value?(expected) && small_json_value?(actual_body)

      diff = formatted
      diff if diff && diff.bytesize <= 2000
    end

    def formatted
      diff = body_diff
      unless diff.empty?
        # StringIO transcodes mixed encodings written by pretty_print.
        return "Body diff:\n #{PP.pp(diff, StringIO.new(+"")).string}"
      end

      return if request_signature.json_headers?
      type = Util::ContentType.media_type(request_signature.content_type)
      return unless type.empty? || type.start_with?("text/") ||
        Util::ContentType.body_format(type) == :xml

      text = TextBodyDiff.between(request_stub_body, actual_body)
      "Body diff (- expected, + actual):\n#{text}" if text
    end

    def body_diff
      return {} unless request_signature_diffable? && request_stub_diffable?

      # For a Ruby hash or array, 1 matches 1.0. A JSON string matches by bytes.
      strict = String === request_stub_body
      Hashdiff.diff(request_signature_body_hash, request_stub_body_hash, strict: strict) do |_path, actual, expected|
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

    def small_json_value?(body)
      if String === body
        return false if body.bytesize > 16_384
        body = WebMock::Util::Parsers::JSON.parse(body)
      end
      # Hashdiff uses LCS for arrays, including nested arrays. Limit the total
      # number of values before starting it. Unknown matchers need the history.
      pending = [body]
      remaining = 128
      until pending.empty?
        value = pending.pop
        remaining -= 1
        case value
        when Hash
          return false if value.size + pending.size > remaining
          value.each do |key, item|
            # A dotted Hashdiff path cannot distinguish "a.b" from {"a"=>{"b"=>...}}.
            return false unless String === key && key.bytesize <= 2000 && !key.match?(/[.\[\]]/)
            pending << item
          end
        when Array
          return false if value.size + pending.size > remaining
          pending.concat(value)
        when String
          return false unless value.instance_of?(String) && value.bytesize <= 2000
        when Integer, Float, true, false, nil
          # JSON scalars.
        else
          return false
        end
      end
      true
    end

    def request_signature_diffable?
      request_signature.json_headers? && request_signature_parseable_json?
    end

    def request_stub_diffable?
      expected = request_stub_body
      return small_json_value?(expected) && small_json_value?(actual_body) if Array === expected

      Hash === expected || request_stub_parseable_json?
    end

    # Bodies are read as WebMock reads them for matching.
    def request_signature_body_hash
      WebMock::Util::Parsers::JSON.parse(actual_body)
    end

    def request_stub_body_hash
      return request_stub_body if Hash === request_stub_body || Array === request_stub_body

      WebMock::Util::Parsers::JSON.parse(request_stub_body)
    end

    def request_stub_body
      pattern = BodyPattern === request_stub ? request_stub : request_stub.request_pattern&.body_pattern
      pattern&.pattern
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
