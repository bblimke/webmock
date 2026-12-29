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
        query_hash.inject(empty_accumulator.dup) do |accumulator, (key, value)|
          if options[:notation] == :flat_array
            accumulator << [key, value]
          else
            accumulator[key] = dehash_value(value)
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

        unless new_query_values.is_a?(Array)
          unless new_query_values.respond_to?(:to_hash)
            raise TypeError,
                  "Can't convert #{new_query_values.class} into Hash."
          end
          new_query_values = new_query_values.to_hash
          new_query_values = new_query_values.inject([]) do |object, (key, value)|
            key = key.to_s if key.is_a?(::Symbol) || key.nil?
            if value.is_a?(Array) && value.empty?
              object << [key.to_s + '[]']
            elsif value.is_a?(Array)
              value.each { |v| object << [key.to_s + '[]', v] }
            elsif value.is_a?(Hash)
              value.each { |k, v| object << ["#{key.to_s.b}[#{k.to_s.b}]", v]}
            else
              object << [key.to_s, value]
            end
            object
          end
          # Useful default for OAuth and caching.
          # Only to be used for non-Array inputs. Arrays should preserve order.
          begin
            new_query_values = new_query_values.sort # may raise for non-comparable values
          rescue NoMethodError, ArgumentError
            # sort by key only and keep the order of values with the same key
            new_query_values = new_query_values.each_with_index.sort_by { |(key, _), index| [key, index] }.map(&:first)
          end
        end

        buffer = ''.dup
        new_query_values.each do |parent, value|
          encoded_parent = ::Addressable::URI.encode_component(
              parent.dup, ::Addressable::URI::CharacterClasses::UNRESERVED
          )
          buffer << "#{to_query(encoded_parent, value, options)}&"
        end
        buffer.chop
      end

      def dehash(hash)
        hash.transform_values! { |value| dehash_value(value) }
        if hash != {} && hash.keys.all? { |key| key =~ /\A\d+\z/ }
          # By number, then by text, so "01" and "1" keep a fixed order
          hash.sort_by { |key, _| [key.to_i, key] }.map(&:last)
        else
          hash
        end
      end

      # A query such as a[][b][0][c]=1 produces an array whose element holds
      # {"0" => ...}, so the numeric keys have to be collapsed inside arrays too.
      def dehash_value(value)
        case value
        when ::Hash  then dehash(value)
        when ::Array then value.map { |element| dehash_value(element) }
        else value
        end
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
          value.sort!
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
