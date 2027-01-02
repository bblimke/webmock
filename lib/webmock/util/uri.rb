# frozen_string_literal: true

module WebMock

  module Util

    class URI
      module CharacterClasses
        USERINFO = Addressable::URI::CharacterClasses::UNRESERVED + Addressable::URI::CharacterClasses::SUB_DELIMS + "\\:"
      end

      ADDRESSABLE_URIS = Hash.new do |hash, key|
        hash[key] = Addressable::URI.heuristic_parse(key)
      end

      # Keyed by query notation, then by URI, so changing
      # Config.instance.query_values_notation applies to URIs seen before.
      NORMALIZED_URIS = Hash.new do |by_notation, notation|
        by_notation[notation] = Hash.new do |hash, uri|
          normalized_uri = WebMock::Util::URI.heuristic_parse(uri)
          if normalized_uri.query_values
            sorted_query_values = sort_query_values(WebMock::Util::QueryMapper.query_to_values(normalized_uri.query, notation: notation, preserve_indexes: true) || {})
            normalized_uri.query = WebMock::Util::QueryMapper.values_to_query(sorted_query_values, notation: notation)
          end
          normalized_uri = normalized_uri.normalize #normalize! is slower
          # A fragment is never sent in an HTTP request, so a stub or a
          # request URI copied with one must match the same URI without it.
          normalized_uri.fragment = nil
          normalized_uri.query = normalized_uri.query.gsub("+", "%2B") if normalized_uri.query
          normalized_uri.port = normalized_uri.inferred_port unless normalized_uri.port
          hash[uri] = normalized_uri
        end
      end

      def self.heuristic_parse(uri)
        ADDRESSABLE_URIS[uri].dup
      end

      def self.normalize_uri(uri)
        return uri if uri.is_a?(Regexp)
        uri = 'http://' + uri unless uri.match(%r{^https?://}i) if uri.is_a?(String)
        NORMALIZED_URIS[Config.instance.query_values_notation][uri].dup
      end

      def self.variations_of_uri_as_strings(uri_object, only_with_scheme: false)
        normalized_uri = normalize_uri(uri_object.dup).freeze
        uris = [ normalized_uri ]

        if normalized_uri.path == '/'
          uris = uris_with_trailing_slash_and_without(uris)
        end

        if normalized_uri.port == Addressable::URI.port_mapping[normalized_uri.scheme]
          uris = uris_with_inferred_port_and_without(uris)
        end

        uris = uris_encoded_and_unencoded(uris)

        if normalized_uri.scheme == "http" && !only_with_scheme
          uris = uris_with_scheme_and_without(uris)
        end

        uris.map {|uri| uri.to_s.gsub(/^\/\//,'') }.uniq
      end

      def self.strip_default_port_from_uri_string(uri_string)
        case uri_string
        when %r{^http://}  then uri_string.sub(%r{\A(http://[^/?#]+):80(?=[/?#]|\z)}, '\1')
        when %r{^https://} then uri_string.sub(%r{\A(https://[^/?#]+):443(?=[/?#]|\z)}, '\1')
        else uri_string
        end
      end

      def self.encode_unsafe_chars_in_userinfo(userinfo)
        Addressable::URI.encode_component(userinfo, WebMock::Util::URI::CharacterClasses::USERINFO)
      end

      def self.is_uri_localhost?(uri)
        uri.is_a?(Addressable::URI) &&
        %w(localhost 127.0.0.1 0.0.0.0 [::1]).include?(uri.host)
      end

      private

      def self.sort_query_values(query_values)
        if query_values.is_a?(Hash)
          Hash[*query_values.sort.inject([]) { |values, pair| values + pair}]
        else
          # Pairs from :flat_array. A key without "=" has a nil value, which
          # can't be compared with a string, so it comes first.
          query_values.sort_by { |key, value| value.nil? ? [key, 0, ""] : [key, 1, value] }
        end
      end

      def self.uris_with_inferred_port_and_without(uris)
        uris.map { |uri|
          [ uri, uri.omit(:port)]
        }.flatten
      end

      def self.uris_encoded_and_unencoded(uris)
        uris.map do |uri|
          [
            uri.to_s.force_encoding(Encoding::ASCII_8BIT),
            Addressable::URI.unencode(uri, String).force_encoding(Encoding::ASCII_8BIT).freeze
          ]
        end.flatten
      end

      def self.uris_with_scheme_and_without(uris)
        uris.map { |uri|
          [ uri, uri.gsub(%r{^https?://},"").freeze ]
        }.flatten
      end

      def self.uris_with_trailing_slash_and_without(uris)
        uris.map { |uri|
          [ uri, uri.omit(:path).freeze ]
        }.flatten
      end

    end
  end

end
