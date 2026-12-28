# frozen_string_literal: true

module WebMock
  class RequestExecutionVerifier

    attr_accessor :request_pattern, :expected_times_executed, :times_executed, :at_least_times_executed, :at_most_times_executed

    def initialize(request_pattern = nil, expected_times_executed = nil, at_least_times_executed = nil, at_most_times_executed = nil)
      @request_pattern = request_pattern
      @expected_times_executed = expected_times_executed
      @at_least_times_executed = at_least_times_executed
      @at_most_times_executed = at_most_times_executed
    end

    def matches?
      @times_executed =
        RequestRegistry.instance.times_executed(@request_pattern)

      if @at_least_times_executed
        @times_executed >= @at_least_times_executed
      elsif @at_most_times_executed
        @times_executed <= @at_most_times_executed
      else
        @times_executed == (@expected_times_executed || 1)
      end
    end

    def does_not_match?
      @times_executed =
      RequestRegistry.instance.times_executed(@request_pattern)
      if @at_least_times_executed
        @times_executed < @at_least_times_executed
      elsif @at_most_times_executed
        @times_executed > @at_most_times_executed
      elsif @expected_times_executed
        @times_executed != @expected_times_executed
      else
        @times_executed == 0
      end
    end

    def description
      "request #{request_pattern} #{quantity_phrase.strip}"
    end

    def failure_message
      failure_message_phrase(false)
    end

    def failure_message_when_negated
      failure_message_phrase(true)
    end

    def self.executed_requests_message
      "\n\nThe following requests were made:\n\n#{RequestRegistry.instance}\n" + "="*60
    end

    private

    def failure_message_phrase(is_negated=false)
      negation = is_negated ? "was not" : "was"
      diff = body_diff_message if !is_negated && times_executed == 0 && WebMock.show_body_diff?
      "The request #{Util::MessageString.utf8(request_pattern)} #{negation} expected to execute #{quantity_phrase(is_negated)}but it executed #{times(times_executed)}" +
        (is_negated ? "" : json_body_hint + trailing_slash_hint) +
        (diff || self.class.executed_requests_message)
    end

    # When a single recorded request identifies the mismatch, showing its
    # diff is more useful than listing every unrelated request in the suite.
    def body_diff_message
      parts, body_pattern = RequestPattern.body_for_diagnostics(request_pattern)
      return unless body_pattern
      signature = nil
      RequestRegistry.instance.requested_signatures.each do |candidate, _count|
        next unless parts.all? { |part| part.matches_endpoint_for_diff?(candidate) }
        return if signature
        signature = candidate
      end
      return unless signature

      diff = RequestBodyDiff.new(signature, body_pattern).formatted_for_expectation
      return unless diff

      # Without a body and headers, a signature prints as its method and URL.
      recorded = parts.any?(&:headers_pattern) ? signature : RequestSignature.new(signature.method, signature.uri)
      "\n\nRecorded #{Util::MessageString.utf8(recorded)}\n#{Util::MessageString.utf8(diff)}"
    rescue StandardError
      # The ordinary request history is still available if a pattern can't be displayed.
      nil
    end

    # Only when too few requests matched: with too many, declaring the body
    # as a hash would match even more of them, and a request whose body isn't
    # valid JSON isn't why there are too many.
    def json_body_hint
      return "" unless WebMock.show_body_diff? && too_few_requests_executed?

      RequestRegistry.instance.requested_signatures.each do |request_signature, _|
        hint = JsonBodyHint.expectation_hint(request_pattern, request_signature)
        return "\n\n#{hint}" if hint
      end
      ""
    end

    # Only when too few requests matched, as for json_body_hint.
    def trailing_slash_hint
      return "" unless too_few_requests_executed?

      RequestRegistry.instance.requested_signatures.each do |request_signature, _|
        difference = TrailingSlashHint.difference(request_pattern, request_signature)
        return "\n\n#{TrailingSlashHint::EXPECTATION_HINTS[difference]}" if difference
      end
      ""
    end

    def too_few_requests_executed?
      if @at_least_times_executed
        times_executed < @at_least_times_executed
      elsif @at_most_times_executed
        false
      else
        times_executed < (@expected_times_executed || 1)
      end
    end

    def quantity_phrase(is_negated=false)
      if @at_least_times_executed
        "at least #{times(@at_least_times_executed)} "
      elsif @at_most_times_executed
        "at most #{times(@at_most_times_executed)} "
      elsif @expected_times_executed
        "#{times(@expected_times_executed)} "
      else
        is_negated ? "" : "#{times(1)} "
      end
    end

    def times(times)
      "#{times} time#{ (times == 1) ? '' : 's'}"
    end

  end
end
