# frozen_string_literal: true

module WebMock
  module TextBodyDiff
    # A diff is extra context in a failure message. Bound both the comparison
    # and its output for large documents and uploads.
    def self.between(expected, actual)
      before = text_lines(expected)
      return unless before
      after = text_lines(actual)
      return unless after && (before.size > 1 || after.size > 1)

      require "diff/lcs"
      hunks = ::Diff::LCS.diff(before, after)
      return if hunks.empty? || hunks.sum(&:size) > 8

      text = hunks.map do |changes|
        changes.map { |change| "#{change.action}#{change.element}\n" }.join
      end.join("...\n")
      text if text.bytesize <= 2000
    end

    def self.text_lines(body)
      return unless String === body && body.bytesize <= 64 * 1024
      text = body.encoding == Encoding::BINARY ? body.dup.force_encoding(Encoding::UTF_8) : body.encode(Encoding::UTF_8)
      return unless text.valid_encoding? && !text.match?(/[[:cntrl:]&&[^\t\n\r]]|\r(?!\n)/)
      return if text.count("\n") > 1000

      text.lines(chomp: true)
    rescue EncodingError
      nil
    end
    private_class_method :text_lines
  end
end
