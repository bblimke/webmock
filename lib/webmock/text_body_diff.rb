# frozen_string_literal: true

module WebMock
  module TextBodyDiff
    MAX_CHANGES = 8
    private_constant :MAX_CHANGES

    # A diff is extra context in a failure message. Bound both the comparison
    # and its output for large documents and uploads.
    def self.between(expected, actual)
      before = text_lines(expected)
      return unless before
      after = text_lines(actual)
      return unless after && (before.size > 1 || after.size > 1)
      # A line found on one side only is a change in any diff, so unrelated
      # bodies, such as other stubs for a SOAP URL, are ruled out cheaply.
      return if (before - after).size + (after - before).size > MAX_CHANGES

      # Loaded on first use, so a suite that never diffs text doesn't load it.
      require "diff/lcs"
      require "diff/lcs/hunk"
      hunks = ::Diff::LCS.diff(before, after)
      return if hunks.empty? || hunks.sum(&:size) > MAX_CHANGES

      offset = 0
      text = hunks.map do |changes|
        hunk = ::Diff::LCS::Hunk.new(before, after, changes, 0, offset)
        offset = hunk.file_length_difference
        hunk.diff(:unified) + "\n"
      end.join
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
