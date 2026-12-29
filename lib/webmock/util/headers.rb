# frozen_string_literal: true

module WebMock

  module Util

    class Headers

      STANDARD_HEADER_DELIMITER = '-'
      NONSTANDARD_HEADER_DELIMITER = '_'
      JOIN = ', '

      def self.normalize_headers(headers)
        return nil unless headers

        headers.each_with_object({}) do |(name, value), new_headers|
          normalized_name = normalize_name(name)
          normalized_value =
            case value
            when Regexp then value
            when Array then (value.size == 1) ? value.first.to_s : value.map(&:to_s).sort
            else value.to_s
            end
          # The same header can arrive under different spellings, such as
          # "Accept" from the user and "accept" added by a library. Those are
          # repeated field lines of one header, so keep every value instead
          # of letting the last spelling overwrite the earlier ones.
          if normalized_value == []
            # An empty array clears values given under an earlier spelling.
            new_headers[normalized_name] = []
          elsif new_headers.key?(normalized_name) &&
             !normalized_value.is_a?(Regexp) && !new_headers[normalized_name].is_a?(Regexp)
            new_headers[normalized_name] =
              (Array(new_headers[normalized_name]) + Array(normalized_value)).sort
          else
            new_headers[normalized_name] = normalized_value
          end
        end
      end

      # Request matching sorts repeated values. In responses the last cookie
      # of the same name wins, and transfer codings apply in the order given.
      # Some suites replace normalize_headers with a one-argument method.
      ORDERED_RESPONSE_HEADERS = %w[Set-Cookie Transfer-Encoding].freeze
      private_constant :ORDERED_RESPONSE_HEADERS

      def self.normalize_response_headers(headers)
        normalized = normalize_headers(headers)
        return normalized unless normalized.is_a?(Hash) && ORDERED_RESPONSE_HEADERS.any? { |name| normalized[name].is_a?(Array) }

        ordered = {}
        headers.each do |name, values|
          name = normalize_name(name)
          next unless ORDERED_RESPONSE_HEADERS.include?(name) && normalized[name].is_a?(Array)
          ordered[name] = values == [] ? [] : (ordered[name] || []) + Array(values).map(&:to_s)
        end
        normalized.merge(ordered)
      end

      def self.sorted_headers_string(headers)
        headers = WebMock::Util::Headers.normalize_headers(headers)
        str = '{'.dup
        str << headers.map do |k,v|
          v = case v
            when Regexp then v.inspect
            when Array then "["+v.map{|w| "'#{w.to_s}'"}.join(", ")+"]"
            else "'#{v.to_s}'"
          end
          "'#{k}'=>#{v}"
        end.sort.join(", ")
        str << '}'
      end

      def self.pp_headers_string(headers)
        headers = WebMock::Util::Headers.normalize_headers(headers)
        seperator = "\n\t "
        str = "{#{seperator} ".dup
        str << headers.map do |k,v|
          v = case v
            when Regexp then v.inspect
            when Array then "["+v.map{|w| "'#{w.to_s}'"}.join(", ")+"]"
            else "'#{v.to_s}'"
          end
          "'#{k}'=>#{v}"
        end.sort.join(",#{seperator} ")
        str << "\n    }"
      end

      def self.decode_userinfo_from_header(header)
        header.sub(/^Basic /, "").unpack("m").first
      end

      def self.basic_auth_header(*credentials)
        strict_base64_encoded = [credentials.join(':')].pack("m0")
        "Basic #{strict_base64_encoded.chomp}"
      end

      def self.normalize_name(name)
        spelling = name.to_s
        spelling = spelling.tr(NONSTANDARD_HEADER_DELIMITER, STANDARD_HEADER_DELIMITER) if Symbol === name
        spelling.split(/([-_])/).map!(&:capitalize).join
      end

    end

  end

end
