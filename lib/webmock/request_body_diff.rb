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

    def formatted_for_expectation
      return formatted unless request_signature.json_headers?
      return if Hash === request_stub_body && request_stub_body.empty? # matches any JSON object

      message = formatted_json(bounded: true)
      message if message && message.bytesize <= 2000
    end

    def formatted
      return formatted_json if request_signature.json_headers?

      type = Util::ContentType.media_type(request_signature.content_type)
      return unless type.empty? || type.start_with?("text/") ||
        Util::ContentType.body_format(type) == :xml

      text = TextBodyDiff.between(request_stub_body, actual_body)
      "Body diff (- expected, + actual):\n#{text}" if text
    end

    def body_diff
      bodies = json_bodies if request_signature.json_headers?
      bodies ? compare_json(*bodies) : {}
    end

    attr_reader :request_signature, :request_stub
    private :request_signature, :request_stub

    private

    def json_bodies(bounded: false)
      expected = request_stub_body
      actual = actual_body
      return unless String === actual && (Hash === expected || Array === expected || String === expected)

      bounded ||= Array === expected
      if bounded
        return if actual.bytesize > 16_384 || (String === expected && expected.bytesize > 16_384)
      end
      actual = Util::Parsers::JSON.parse(actual)
      expected = Util::Parsers::JSON.parse(expected) if String === expected
      return if bounded && !(small_json_value?(expected) && small_json_value?(actual))

      [actual, expected]
    rescue Util::Parsers::ParseError
      nil
    end

    def compare_json(actual, expected, array_path: false)
      # For a Ruby hash or array, 1 matches 1.0. A JSON string matches by bytes.
      Hashdiff.diff(actual, expected, strict: String === request_stub_body, array_path: array_path) do |_path, got, wanted|
        begin
          true if Regexp === wanted && String === got && wanted.match?(got)
        rescue EncodingError
          nil
        end
      end
    end

    def formatted_json(bounded: false)
      bodies = json_bodies(bounded: bounded)
      return unless bodies
      changes = compare_json(*bodies, array_path: true)
      return if changes.empty?

      changes = array_changes_for_display(changes, *bodies)
      fields = "Body diff:\n#{changes.map { |change| describe_change(*change) }.join}"
      return fields if changes.size == 1

      actual, expected = bodies
      # The request parser produces plain JSON values. A Ruby expectation can
      # instead contain matchers or objects with their own JSON serializers.
      expected = json_for_display(expected, fields.length)
      return fields unless expected
      actual = json_for_display(actual, fields.length - expected.length)
      return fields unless actual && actual != expected

      both = "Body mismatch:\n  Expected: #{expected}\n  Got:      #{actual}\n"
      both.length <= fields.length ? both : fields
    end

    # Hashdiff's array edits use positions in a partially edited array.
    # A single replacement has an unambiguous index. For a sequence of
    # edits, use the two original arrays to decide what to show.
    # Hashdiff 2 reports a replaced item as one "~" edit. Earlier versions
    # report a "-" and a "+" at the same index. All versions use "~" for
    # two blank items compared in place, so those edits are shown as they are.
    def array_changes_for_display(changes, actual, expected)
      groups = changes.group_by do |_op, path, *|
        index = path.index { |part| Integer === part }
        index ? path.take(index) : path
      end
      groups.flat_map do |path, edits|
        next edits if edits.size == 1
        next edits unless edits.any? do |op, parts, got, wanted|
          Integer === parts.last && !(op == "~" && blank_item?(got) && blank_item?(wanted))
        end
        removed, added = edits
        if edits.size == 2 && removed[0] == "-" && added[0] == "+" && removed[1] == added[1]
          [["~", removed[1], removed[2], added[2]]]
        else
          got = path.empty? ? actual : actual.dig(*path)
          wanted = path.empty? ? expected : expected.dig(*path)
          array_replacement_changes(path, got, wanted)
        end
      end
    end

    # Hashdiff ignores nil, false and empty containers when it measures how
    # similar two items are, so it pairs any two of them.
    def blank_item?(value)
      case value
      when Hash then value.each_value.all? { |item| blank_item?(item) }
      when Array then value.all? { |item| blank_item?(item) }
      else !value
      end
    end

    def array_replacement_changes(path, actual, expected)
      whole = ["~", path, actual, expected]
      return [whole] unless Array === actual && Array === expected && actual.size == expected.size

      # Use the original positions on both sides. Compare plain JSON values
      # so formatting a failure never evaluates a matcher in the array.
      literal = catch(:skip_json_display) { plain_json(expected, 0) {} }
      return [whole] unless literal

      strict = String === request_stub_body
      positions = []
      actual.each_index do |i|
        equal = strict ? actual[i].eql?(literal[i]) : actual[i] == literal[i]
        positions << ["~", path + [i], actual[i], literal[i]] unless equal
      end
      return [whole] if positions.empty?

      length = positions.sum { |change| describe_change(*change).length }
      length < describe_change(*whole).length ? positions : [whole]
    end

    def describe_change(operation, path, value, expected = nil)
      label = +""
      path.each do |key|
        if Integer === key
          label << "[#{key}]"
        elsif String === key && key.ascii_only? && key.match?(/\A[\w-]+\z/)
          label << "." unless label.empty?
          label << key
        else
          label << "[#{display_value(key)}]"
        end
      end
      kind = Integer === path.last ? "item" : "field"
      description = case operation
      when "~" then "expected #{display_value(expected)}, got #{display_value(value)}"
      when "+" then "expected #{display_value(value)}, but the #{kind} was missing"
      when "-" then "unexpected #{kind} with value #{display_value(value)}"
      end
      "  #{label.empty? ? '(root)' : label}: #{description}\n"
    end

    def display_value(value)
      json = json_for_display(value)
      return json if json
      # Matchers may pretty-print fragments in different encodings.
      PP.singleline_pp(value, StringIO.new(+"")).string
    end

    # Use plain JSON values so a Ruby body pattern cannot run its own to_json.
    # Sorting both sets of keys puts corresponding fields in the same order.
    def json_for_display(value, limit = nil)
      catch(:skip_json_display) do
        plain = plain_json(value, 0) do |length|
          if limit
            limit -= length
            throw :skip_json_display if limit < 0
          end
        end
        ::JSON.generate(plain)
      end
    rescue ::JSON::JSONError, EncodingError
      nil
    end

    def plain_json(value, depth, &count)
      # Match JSON.generate's nesting limit and stop cyclic Ruby patterns.
      throw :skip_json_display if depth > 100
      case value
      when Hash
        yield value.size * 2
        value.map do |key, entry|
          throw :skip_json_display unless String === key
          [plain_json(key, depth + 1, &count), plain_json(entry, depth + 1, &count)]
        end.sort.to_h
      when Array
        yield value.size
        value.map { |item| plain_json(item, depth + 1, &count) }
      when String
        throw :skip_json_display unless value.ascii_only? || value.encoding == Encoding::UTF_8
        yield value.length
        String.new(value)
      when Integer, Float, true, false, nil
        value
      else
        throw :skip_json_display
      end
    end

    def small_json_value?(value)
      # Hashdiff uses LCS for arrays, including nested arrays. Limit the total
      # number of values before starting it on the assertion path.
      remaining = 128
      pending = [value]
      until pending.empty?
        item = pending.pop
        remaining -= 1
        case item
        when Hash
          return false if item.size + pending.size > remaining
          item.each do |key, entry|
            return false unless String === key && key.bytesize <= 2000
            pending << entry
          end
        when Array
          return false if item.size + pending.size > remaining
          pending.concat(item)
        when String
          return false unless item.instance_of?(String) && item.bytesize <= 2000
        when Integer, Float, true, false, nil
          # JSON scalars.
        else
          return false
        end
      end
      true
    end

    def request_stub_body
      pattern = BodyPattern === request_stub ? request_stub : request_stub.request_pattern&.body_pattern
      pattern&.pattern
    end

    def actual_body
      request_signature.serialized_body || request_signature.body
    end
  end
end
