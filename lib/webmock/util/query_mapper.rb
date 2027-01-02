# frozen_string_literal: true

module WebMock::Util
  class QueryMapper
    # A Ruby Array already means bracketed parameters (a[]=1&a[]=2).
    RepeatedValues = Struct.new(:values)

    class << self
      #This class is based on Addressable::URI pre 2.3.0

      ##
      # Converts the query component to a Hash value.
      #
      # @option [Symbol] notation
      #   May be one of <code>:flat</code>, <code>:dot</code>, or
      #   <code>:subscript</code>. The <code>:dot</code> notation is not
      #   supported for assignment. Default value is <code>:subscript</code>.
      #
      # @return [Hash, Array] The query string parsed as a Hash or Array object.
      #
      # @example
      #   WebMock::Util::QueryMapper.query_to_values("?one=1&two=2&three=3")
      #   #=> {"one" => "1", "two" => "2", "three" => "3"}
      #   WebMock::Util::QueryMapper("?one[two][three]=four").query_values
      #   #=> {"one" => {"two" => {"three" => "four"}}}
      #   WebMock::Util::QueryMapper.query_to_values("?one.two.three=four",
      #     :notation => :dot
      #   )
      #   #=> {"one" => {"two" => {"three" => "four"}}}
      #   WebMock::Util::QueryMapper.query_to_values("?one[two][three]=four",
      #     :notation => :flat
      #   )
      #   #=> {"one[two][three]" => "four"}
      #   WebMock::Util::QueryMapper.query_to_values("?one.two.three=four",
      #     :notation => :flat
      #   )
      #   #=> {"one.two.three" => "four"}
      #   WebMock::Util::QueryMapper(
      #     "?one[two][three][]=four&one[two][three][]=five"
      #   )
      #   #=> {"one" => {"two" => {"three" => ["four", "five"]}}}
      #   WebMock::Util::QueryMapper.query_to_values(
      #     "?one=two&one=three").query_values(:notation => :flat_array)
      #   #=> [['one', 'two'], ['one', 'three']]
      def query_to_values(query, options={})
        return nil if query.nil?
        query = query.dup.force_encoding('utf-8') if query.respond_to?(:force_encoding)

        options[:notation] ||= :subscript

        if ![:flat, :dot, :subscript, :flat_array].include?(options[:notation])
          raise ArgumentError,
                'Invalid notation. Must be one of: ' +
                '[:flat, :dot, :subscript, :flat_array].'
        end

        empty_accumulator = :flat_array == options[:notation] ? [] : {}

        query_array = collect_query_parts(query)

        query_hash = collect_query_hash(query_array, empty_accumulator, options)

        if options[:notation] == :subscript && options.fetch(:preserve_repeated, true) && query_array.size > 1
          preserve_repeated_keys(query_hash, query_array)
        end
        normalize_query_hash(query_hash, empty_accumulator, options)
      end

      def normalize_query_hash(query_hash, empty_accumulator, options)
        # Explicit indexes, as in street[0]=foo, are kept as hash keys only
        # when the caller asks for it. Query matching does, so the indexes
        # survive normalisation; form body matching keeps the historical
        # array, so existing body stubs are unaffected.
        preserve_indexes = options[:notation] == :subscript && options[:preserve_indexes]
        query_hash.inject(empty_accumulator.dup) do |accumulator, (key, value)|
          if options[:notation] == :flat_array
            accumulator << [key, value]
          else
            accumulator[key] = dehash_value(value, preserve_indexes)
          end
          accumulator
        end
      end

      def collect_query_parts(query)
        query.split('&').reject(&:empty?).map do |pair|
          key, value = pair.split('=', 2)
          key = utf8_or_binary(Addressable::URI.unencode_component(key.tr('+', ' ')))
          value = Addressable::URI.unencode_component(value.tr('+', ' ')) unless value.nil?
          [key, value]
        end
      end

      # A key with an invalid byte may still contain valid UTF-8 parent or child names.
      def utf8_or_binary(name)
        name = name.dup.force_encoding(Encoding::UTF_8) unless name.encoding == Encoding::UTF_8
        name.valid_encoding? ? name : name.b
      end
      private :utf8_or_binary

      def preserve_repeated_keys(query_hash, pairs)
        # Leave bracketed and mixed forms to the existing subscript parser.
        pairs.group_by { |key, _| utf8_or_binary(key[/\A[^\[\]]*/]) }.each do |name, entries|
          if entries.size > 1 && entries.all? { |key, _| key == name }
            query_hash[name] = RepeatedValues.new(entries.map(&:last))
          end
        end
      end

      def collect_query_hash(query_array, empty_accumulator, options)
        query_array.inject(empty_accumulator.dup) do |accumulator, (key, value)|
          self.__send__("fill_accumulator_for_#{options[:notation]}", accumulator, key, value)
          accumulator
        end
      end

      def fill_accumulator_for_flat(accumulator, key, value)
        if accumulator[key]
          raise ArgumentError, "Key was repeated: #{key.inspect}"
        end
        accumulator[key] = value
      end

      def fill_accumulator_for_flat_array(accumulator, key, value)
        accumulator << [key, value]
      end

      def fill_accumulator_for_dot(accumulator, key, value)
        array_value = false
        subkeys = key.split(".")
        subkeys.map! { |part| utf8_or_binary(part) } if key.encoding == Encoding::BINARY
        current_hash = accumulator
        subkeys[0..-2].each do |subkey|
          current_hash[subkey] = {} unless current_hash[subkey]
          current_hash = current_hash[subkey]
        end
        if array_value
          if current_hash[subkeys.last] && !current_hash[subkeys.last].is_a?(Array)
            current_hash[subkeys.last] = [current_hash[subkeys.last]]
          end
          current_hash[subkeys.last] = [] unless current_hash[subkeys.last]
          current_hash[subkeys.last] << value
        else
          current_hash[subkeys.last.to_s] = value
        end
      end

      def fill_accumulator_for_subscript(accumulator, key, value)
        current_node = accumulator
        subkeys = key.split(/(?=\[[^\[\]]+)/)
        subkeys.map! { |part| utf8_or_binary(part) } if key.encoding == Encoding::BINARY
        subkeys[0..-2].each_with_index do |subkey, index|
          node = subkey =~ /\[\]\z/ ? [] : {}
          current_node = array_element_for(current_node, subkeys[index..-1]) if current_node.is_a? Array
          subkey = subkey.gsub(/[\[\]]/, '')
          current_node[subkey] = node unless current_node[subkey]
          current_node = current_node[subkey]
        end
        last_key = subkeys.last.to_s
        array_value = !!(last_key =~ /\[\]$/)
        last_key = last_key.gsub(/[\[\]]/, '')
        if current_node.is_a? Array
          # Unlike in Rack, a final key that the last hash already has starts
          # a new hash even with [], so a[][b][]=1&a[][b][]=2 makes two hashes
          last = current_node.last
          current_node << {} unless last.is_a?(Hash) && !last.key?(last_key)
          if array_value
            (current_node.last[last_key] ||= []) << value
          else
            current_node.last[last_key] = value
          end
        else
          if array_value
            if current_node.is_a?(Hash)
              current_node[last_key] = [current_node[last_key]].compact unless current_node[last_key].is_a?(Array)
            else
              # A value is in the way, as in x=5&x[5][]=1, so do what older versions did
              current_node[last_key] ||= []
            end
            current_node[last_key] << value unless value.nil?
          else
            current_node[last_key] = value
          end
        end
      end

      # Returns the hash in an array of hashes that a nested key goes into.
      # As in Rack, that is the last hash, unless the rest of the key is
      # already set there, so a[][b][c]=1&a[][b][c]=2 makes two hashes.
      def array_element_for(array, subkeys)
        last = array.last
        return last if last.is_a?(Hash) && key_path_free?(last, subkeys)
        array << {}
        array.last
      end

      # Whether the rest of a key fits into the hash without replacing a
      # value. A part ending in [] fits while it holds an array.
      def key_path_free?(hash, subkeys)
        subkeys.each_with_index do |subkey, index|
          key = subkey.gsub(/[\[\]]/, '')
          return true unless hash.key?(key)
          value = hash[key]
          return value.is_a?(Array) if subkey.end_with?('[]')
          return false if index == subkeys.size - 1 || !value.is_a?(Hash)
          hash = value
        end
        false
      end

      ##
      # Sets the query component for this URI from a Hash object.
      # This method produces a query string using the :subscript notation.
      # An empty Hash will result in a nil query.
      #
      # @param [Hash, #to_hash, Array] new_query_values The new query values.
      def values_to_query(new_query_values, options = {})
        options[:notation] ||= :subscript
        return if new_query_values.nil?

        flattened = false
        unless new_query_values.is_a?(Array)
          unless new_query_values.respond_to?(:to_hash)
            raise TypeError,
                  "Can't convert #{new_query_values.class} into Hash."
          end
          new_query_values = new_query_values.to_hash
          # Flatten nested Hashes and Arrays into pairs, so an Array
          # serialises with [] and an indexed Hash with its indexes, at
          # any depth, instead of an Array nested in a Hash gaining
          # explicit indexes it never had. Hash keys are sorted at each
          # level, a useful default for OAuth and caching, while Array
          # order is preserved, so street[]=bar&street[]=foo stays in
          # that order rather than being sorted by value.
          flattened = true
          new_query_values = new_query_values
            .sort_by { |key, _| natural_key(key.to_s) }
            .flat_map { |key, value| query_pairs(key.to_s, value) }
        end

        buffer = ''.dup
        new_query_values.each do |parent, value|
          encoded_parent = if flattened
            encode_query_key(parent)
          else
            ::Addressable::URI.encode_component(
              parent.dup, ::Addressable::URI::CharacterClasses::UNRESERVED
            )
          end
          buffer << "#{to_query(encoded_parent, value, options)}&"
        end
        buffer.chop
      end

      def dehash(hash, preserve_indexes = false)
        hash.transform_values! { |value| dehash_value(value, preserve_indexes) }
        if !preserve_indexes && hash != {} && hash.keys.all? { |key| key =~ /\A\d+\z/ }
          # By number, then by text, so "01" and "1" keep a fixed order
          hash.sort_by { |key, _| [key.to_i, key] }.map(&:last)
        else
          hash
        end
      end

      # A query such as a[][b][0][c]=1 produces an array whose element holds
      # {"0" => ...}, so the numeric keys have to be collapsed inside arrays too.
      def dehash_value(value, preserve_indexes = false)
        case value
        when ::Hash  then dehash(value, preserve_indexes)
        when ::Array then value.map { |element| dehash_value(element, preserve_indexes) }
        else value
        end
      end

      # Whether a Hash holds explicit indexes, as parsed from
      # street[0]=foo&street[1]=bar with preserve_indexes.
      def indexed_hash?(value)
        value.is_a?(::Hash) && !value.empty? &&
          value.keys.all? { |key| key.is_a?(String) && key.match?(/\A\d+\z/) }
      end

      # The values of an indexed hash in index order.
      def indexed_values(hash)
        hash.sort_by { |key, _| [key.to_i, key] }.map(&:last)
      end

      # Sort key that orders digit runs by number, so street[2] comes
      # before street[10] in a normalised query.
      def natural_key(key)
        key.to_s.b.split(/(\d+)/n).map do |part|
          part.match?(/\A\d+\z/n) ? [1, part.to_i, part] : [0, part]
        end
      end

      # The [key, value] pairs of a nested query value, with Hash keys
      # in brackets and Array elements as []. An Array nested inside an
      # Array element keeps explicit indexes, as [] at both levels
      # would not parse back into separate elements.
      def query_pairs(key, value, in_array_element = false)
        case value
        when ::Hash
          return [[key, value]] if value.empty?
          value.sort_by { |k, _| natural_key(k.to_s) }
            .flat_map { |k, v| query_pairs("#{key.to_s.b}[#{k.to_s.b}]", v, in_array_element) }
        when ::Array
          return [[key + '[]']] if value.empty?
          if in_array_element
            value.each_with_index.flat_map { |element, i| query_pairs("#{key}[#{i}]", element, true) }
          else
            value.flat_map { |element| query_pairs(key + '[]', element, true) }
          end
        else
          [[key, value]]
        end
      end

      # Encodes a flattened key the way values_to_query always has: the
      # name and its first bracket segment are encoded, deeper segments
      # keep their brackets, as in one%5B%5D[foo].
      def encode_query_key(key)
        closing = key.index(']')
        return ::Addressable::URI.encode_component(key.dup, ::Addressable::URI::CharacterClasses::UNRESERVED) unless closing
        encoded = ::Addressable::URI.encode_component(key[0..closing].dup, ::Addressable::URI::CharacterClasses::UNRESERVED)
        encoded + key[(closing + 1)..]
      end

      ##
      # Joins and converts parent and value into a properly encoded and
      # ordered URL query.
      #
      # @private
      # @param [String] parent an URI encoded component.
      # @param [Array, Hash, Symbol, #to_str] value
      #
      # @return [String] a properly escaped and ordered URL query.

      # new_query_values have form [['key1', 'value1'], ['key2', 'value2']]
      def to_query(parent, value, options = {})
        options[:notation] ||= :subscript
        case value
        when RepeatedValues
          value.values.map { |item| to_query(parent, item, options) }.join('&')
        when ::Hash
          value = value.map do |key, val|
            [
              ::Addressable::URI.encode_component(key.to_s.dup, ::Addressable::URI::CharacterClasses::UNRESERVED),
              val
            ]
          end
          value = value.sort_by { |key, _| natural_key(key) }
          buffer = ''.dup
          value.each do |key, val|
            new_parent = options[:notation] != :flat_array ? "#{parent}[#{key}]" : parent
            buffer << "#{to_query(new_parent, val, options)}&"
          end
          buffer.chop
        when ::Array
          buffer = ''.dup
          value.each_with_index do |val, i|
            new_parent = options[:notation] != :flat_array ? "#{parent}[#{i}]" : parent
            buffer << "#{to_query(new_parent, val, options)}&"
          end
          buffer.chop
        when NilClass
          parent
        else
          encoded_value = Addressable::URI.encode_component(
            value.to_s.dup, Addressable::URI::CharacterClasses::UNRESERVED
          )
          "#{parent}=#{encoded_value}"
        end
      end
    end

  end
end
