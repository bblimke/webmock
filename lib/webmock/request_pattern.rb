# frozen_string_literal: true

module WebMock

  module RSpecMatcherDetector
    extend self

    def rSpecHashIncludingMatcher?(matcher)
      rspec_argument_matcher_name(matcher) =~ /R?Spec::Mocks::ArgumentMatchers::HashIncludingMatcher/
    end

    def rSpecHashExcludingMatcher?(matcher)
      rspec_argument_matcher_name(matcher) =~ /R?Spec::Mocks::ArgumentMatchers::HashExcludingMatcher/
    end

    def rSpecAnyArgMatcher?(matcher)
      rspec_argument_matcher_name(matcher) =~ /R?Spec::Mocks::ArgumentMatchers::AnyArgMatcher/
    end

    def rSpecHashMatcher?(matcher)
      rspec_argument_matcher_name(matcher) =~ /R?Spec::Mocks::ArgumentMatchers::Hash(In|Ex)cludingMatcher/
    end

    def rSpecArrayMatcher?(matcher)
      rspec_argument_matcher_name(matcher) =~ /R?Spec::Mocks::ArgumentMatchers::Array(In|Ex)cludingMatcher/
    end

    # WebMock's anything or RSpec's.
    def any_arg_matcher?(matcher)
      WebMock::Matchers::AnyArgMatcher === matcher || rSpecAnyArgMatcher?(matcher)
    end

    # The class name of a possible RSpec matcher, or nil for values that
    # can't be one, which are most values in a pattern. A custom matcher can
    # be a BasicObject, which has no #class.
    def rspec_argument_matcher_name(matcher)
      case matcher
      when String, Symbol, Numeric, Regexp, Hash, Array, nil, true, false then nil
      when ::Object then matcher.class.name
      end
    end

    # Turns RSpec's hash_including or hash_excluding into WebMock's matcher,
    # which compares string keys. Returns anything else as it is.
    def webmock_hash_matcher(matcher)
      if rSpecHashIncludingMatcher?(matcher)
        WebMock::Matchers::HashIncludingMatcher.from_rspec_matcher(matcher)
      elsif rSpecHashExcludingMatcher?(matcher)
        WebMock::Matchers::HashExcludingMatcher.from_rspec_matcher(matcher)
      else
        matcher
      end
    end
  end

  class RequestPattern

    attr_reader :method_pattern, :uri_pattern, :body_pattern, :headers_pattern, :with_block, :proxy_pattern

    # History uses an opaque key so it needn't retain a matcher block or
    # an upload captured by that block. Changing the pattern replaces the key.
    attr_reader :match_token

    # A pattern made of parts that must all match, such as an RSpec expectation
    # with conditions, responds to #patterns. A stub stands for its pattern.
    def self.parts_of(pattern)
      parts = pattern.respond_to?(:patterns) ? pattern.patterns : [pattern]
      parts.map { |part| RequestStub === part ? part.request_pattern : part }
    end

    # The parts of the pattern and the body pattern of the only part that
    # declares a body, or nil when none or several do, or when a part has a
    # block given to with.
    def self.body_for_diagnostics(pattern)
      parts = parts_of(pattern)
      return unless parts.all? { |part| RequestPattern === part && !part.with_block }
      sources = parts.select(&:body_pattern)
      [parts, sources.first.body_pattern] if sources.one?
    end

    def matches_endpoint_for_diff?(signature)
      method_pattern.matches?(signature.method) && uri_pattern.matches_for_body_diff?(signature.uri) &&
        matches_proxy_for_diagnostics?(signature)
    end

    def matches_proxy_for_diagnostics?(signature)
      !proxy_pattern || proxy_pattern.matches_for_diagnostics?(signature)
    end

    def initialize(method, uri, options = {})
      @method_pattern  = MethodPattern.new(method)
      @uri_pattern     = create_uri_pattern(uri)
      @body_pattern    = nil
      @headers_pattern = nil
      @proxy_pattern   = nil
      @with_block      = nil
      assign_options(options)
      @match_token = Object.new if @body_pattern
    end

    def with(options = {}, &block)
      raise ArgumentError.new('#with method invoked with no arguments. Either options hash or block must be specified. Created a block with do..end? Try creating it with curly braces {} instead.') if options.empty? && !block_given?
      assign_options(options)
      # A later call with options only keeps the block given earlier.
      @with_block = block if block
      @match_token = (@body_pattern || @with_block) && Object.new
      self
    end

    def matches?(request_signature)
      return false unless @method_pattern.matches?(request_signature.method) && @uri_pattern.matches?(request_signature.uri)

      token = @match_token
      matched = (@body_pattern.nil? || body_matches?(request_signature)) &&
        (@headers_pattern.nil? || @headers_pattern.matches_request?(request_signature)) &&
        (@proxy_pattern.nil? || @proxy_pattern.matches?(request_signature)) &&
        (@with_block.nil? || @with_block.call(request_signature))
      yield(token, matched) if token && block_given?
      matched
    end

    def to_s
      string = "#{@method_pattern.to_s.upcase}".dup
      string << " #{@uri_pattern.to_s}"
      string << " with body #{@body_pattern.to_s}" if @body_pattern
      string << " with headers #{@headers_pattern.to_s}" if @headers_pattern
      string << " with proxy #{@proxy_pattern.to_s}" if @proxy_pattern
      string << " with given block" if @with_block
      string
    end

    private

    def body_matches?(request)
      serialized_body = request.serialized_body if request.respond_to?(:serialized_body)
      @body_pattern.matches?(request.body, request.content_type, serialized_body)
    end

    def assign_options(options)
      options = WebMock::Util::HashKeysStringifier.stringify_keys!(options)
      %w[body query].each do |key|
        options[key] = WebMock::Util::HashKeysStringifier.stringify_keys!(options[key], deep: true) if options.key?(key)
      end
      HashValidator.new(options).validate_keys('body', 'headers', 'query', 'basic_auth', 'proxy')
      set_basic_auth_as_headers!(options)
      @body_pattern = BodyPattern.new(options['body']) if options.has_key?('body')
      @headers_pattern = HeadersPattern.new(options['headers']) if options.has_key?('headers')
      @proxy_pattern = ProxyPattern.new(options['proxy']) if options.has_key?('proxy')
      @uri_pattern.add_query_params(options['query']) if options.has_key?('query')
    end

    def set_basic_auth_as_headers!(options)
      if basic_auth = options.delete('basic_auth')
        validate_basic_auth!(basic_auth)
        headers = (options['headers'] ||= {})
        if WebMock::Matchers::HashArgumentMatcher === headers || RSpecMatcherDetector.rSpecHashMatcher?(headers)
          raise ArgumentError, "basic_auth can't be combined with headers given as hash_including or " \
                               "hash_excluding. With hash_including, put the Authorization header in it instead."
        end
        options['headers'] = headers = headers.dup if Hash === headers
        headers['Authorization'] = WebMock::Util::Headers.basic_auth_header(basic_auth[0],basic_auth[1])
      end
    end

    def validate_basic_auth!(basic_auth)
      if !basic_auth.is_a?(Array) || basic_auth.map{|e| e.is_a?(String)}.uniq != [true]
        raise "The basic_auth option value should be an array which contains 2 strings: username and password"
      end
    end

    def create_uri_pattern(uri)
      if uri.is_a?(Regexp)
        URIRegexpPattern.new(uri)
      elsif uri.is_a?(Addressable::Template)
        URIAddressablePattern.new(uri)
      elsif uri.respond_to?(:call)
        URICallablePattern.new(uri)
      elsif uri.is_a?(::URI::Generic)
        URIStringPattern.new(uri.to_s)
      elsif uri.respond_to?(:to_str)
        URIStringPattern.new(uri.to_str)
      else
        raise ArgumentError.new("URI should be a String, Regexp, Addressable::Template, a callable object, or respond to #to_str. Got: #{uri.class}")
      end
    end
  end


  class MethodPattern
    # Request signatures store the method as a lower case Symbol, so a method
    # given as a String or in upper case, like "get" or :GET, matches too.
    # Anything else, such as nil, is kept as given and never matches.
    def initialize(pattern)
      @pattern = pattern.respond_to?(:to_sym) ? pattern.to_sym.downcase : pattern
    end

    def matches?(method)
      @pattern == method || @pattern == :any
    end

    def to_s
      @pattern.to_s
    end
  end


  class URIPattern
    include RSpecMatcherDetector

    # A Hash built by expanding a bracketed key such as "street[1]".
    # Inside hash_including or hash_excluding it matches partially, as
    # the bracketed key names one parameter, while a nested Hash given
    # as a Hash keeps matching exactly.
    class BracketedHash < Hash
    end

    def initialize(pattern)
      @pattern = if pattern.is_a?(Addressable::URI) \
                    || pattern.is_a?(Addressable::Template)
        pattern
      elsif pattern.respond_to?(:call)
        pattern
      else
        WebMock::Util::URI.normalize_uri(pattern)
      end
      @query_params = nil
    end

    def add_query_params(query_params)
      query_params = webmock_hash_matcher(query_params)
      @query_params = if query_params.is_a?(Hash) \
              || query_params.is_a?(WebMock::Matchers::HashIncludingMatcher) \
              || query_params.is_a?(WebMock::Matchers::HashExcludingMatcher)
        # Query values are always strings, so expected values such as 1 or
        # true are compared as "1" and "true", in nested matchers too.
        values = WebMock::Util::ValuesStringifier.stringify_query_values(query_params)
        # In subscript notation a bracketed key such as "street[1]" names
        # the same parameter as the request query street[1]=bar, so it is
        # expanded to the nested form the request is parsed into. Other
        # notations keep keys as given.
        if subscript_notation?
          expand_bracketed_keys(values)
        else
          values
        end
      elsif query_params.equal?(:any) \
              || query_params.is_a?(WebMock::Matchers::AnyArgMatcher) \
              || rSpecAnyArgMatcher?(query_params)
        WebMock::Matchers::AnyArgMatcher.new(nil)
      elsif query_params.nil? || query_params.is_a?(String)
        sorted_query_values(WebMock::Util::QueryMapper.query_to_values(query_params, notation: Config.instance.query_values_notation, preserve_indexes: true))
      else
        raise ArgumentError, "Query should be a String, Hash, :any, nil, or a hash_including or hash_excluding matcher. Got: #{query_params.class}"
      end
    end

    def matches?(uri)
      pattern_matches?(uri) && query_params_matches?(uri)
    end

    # Building an error message must not invoke a user's URI or query matcher again.
    def matches_for_body_diff?(uri)
      literal_query?(@query_params) && matches?(uri)
    end

    def to_s
      str = pattern_inspect
      if @query_params
        description = Hash === @query_params ? query_snippet : @query_params.inspect
        str += " with query params #{description}"
      end
      str
    end

    # Ruby source for the URI argument of stub_request, for snippets.
    def to_snippet
      pattern_inspect
    end

    # Ruby source for the query option of with, for snippets, or nil.
    def query_snippet
      params = query_params_for_snippet
      case params
      when nil then nil
      when WebMock::Matchers::AnyArgMatcher then ":any"
      # Pairs of the :flat_array notation, which a query string describes
      when Array then WebMock::Util::QueryMapper.values_to_query(params, notation: :flat_array).inspect
      when Hash
        # Only a query string without matchers keeps repeated keys here. The
        # string pattern moves them into its URI first.
        if params.any? { |_, v| WebMock::Util::QueryMapper::RepeatedValues === v }
          WebMock::Util::QueryMapper.values_to_query(params).inspect
        else
          params.inspect
        end
      else params.inspect
      end
    end

    private

    def query_params_for_snippet
      @query_params
    end

    def literal_query?(value)
      case value
      when Hash then value.values.all? { |item| literal_query?(item) }
      when Array then value.all? { |item| literal_query?(item) }
      when WebMock::Util::QueryMapper::RepeatedValues then true
      when WebMock::Matchers::HashArgumentMatcher
        (value.instance_of?(WebMock::Matchers::HashIncludingMatcher) ||
          value.instance_of?(WebMock::Matchers::HashExcludingMatcher)) && literal_query?(value.expected)
      when Regexp then value.instance_of?(Regexp)
      when String then value.instance_of?(String)
      else value.nil? || value.instance_of?(WebMock::Matchers::AnyArgMatcher)
      end
    end

    def raise_any_query_with_uri_query
      raise ArgumentError, "query: :any can't be combined with a query in the URI #{pattern_inspect}, because no request would match. Remove the query from the URI."
    end

    def pattern_inspect
      @pattern.inspect
    end

    # The default notation, nil, is subscript.
    def subscript_notation?
      [nil, :subscript].include?(Config.instance.query_values_notation)
    end

    def query_params_matches?(uri)
      return true if @query_params.nil?

      query = uri.query
      # A URI without a query has no params, which hash_excluding matches.
      query ||= "" if @query_params.is_a?(WebMock::Matchers::HashArgumentMatcher)
      actual = WebMock::Util::QueryMapper.query_to_values(query, notation: Config.instance.query_values_notation, preserve_indexes: true)
      if @query_params.is_a?(Array)
        # Pairs of the :flat_array notation.
        @query_params == sorted_query_values(actual)
      else
        query_value_matches?(@query_params, actual, false)
      end
    end

    # Compares an expected query value with the parsed request query.
    # An Array matches an indexed Hash, so {street: ["foo", "bar"]}
    # matches ?street[0]=foo&street[1]=bar, in index order. The reverse
    # does not hold: an explicit index, from "street[1]" or from
    # {street: {"1" => "bar"}}, only matches a request that carries
    # that index, not street[]=foo&street[]=bar. With partial, inside
    # hash_including or hash_excluding, a BracketedHash matches a subset
    # of the request parameters; a plain nested Hash still matches
    # exactly, as before.
    def query_value_matches?(expected, actual, partial)
      case expected
      when WebMock::Matchers::HashIncludingMatcher
        actual.is_a?(Hash) && expected.expected.all? do |key, value|
          actual.key?(key) && query_value_matches?(value, actual[key], true)
        end
      when WebMock::Matchers::HashExcludingMatcher
        actual.is_a?(Hash) && expected.expected.all? do |key, value|
          !actual.key?(key) || !query_value_matches?(value, actual[key], true)
        end
      when Hash
        return false unless actual.is_a?(Hash)
        if partial && expected.is_a?(BracketedHash)
          expected.all? do |key, value|
            actual.key?(key) && query_value_matches?(value, actual[key], true)
          end
        else
          expected.size == actual.size && expected.all? do |key, value|
            actual.key?(key) && query_value_matches?(value, actual[key], false)
          end
        end
      when Array
        actual_values = if actual.is_a?(Array)
          actual
        elsif WebMock::Util::QueryMapper.indexed_hash?(actual)
          WebMock::Util::QueryMapper.indexed_values(actual)
        else
          return false
        end
        expected.size == actual_values.size &&
          expected.zip(actual_values).all? { |e, a| query_value_matches?(e, a, false) }
      else
        begin
          expected === actual
        rescue NoMethodError => e
          raise unless e.name == :===
          # A BasicObject value has no ===. It used to be compared by
          # its string form when the query was folded into the URI.
          actual.is_a?(String) && expected.to_s == actual
        end
      end
    end

    # Expands bracketed keys in an expected query Hash or matcher, so
    # {"street[0]" => "foo", "street[1]" => "bar"} becomes
    # {"street" => {"0" => "foo", "1" => "bar"}}, deep-merging with
    # plain keys for the same parameter.
    def expand_bracketed_keys(value)
      case value
      when Hash
        value.each_with_object({}) do |(key, val), expanded|
          val = expand_bracketed_keys(val)
          if (pair = bracketed_key_pair(key, val))
            merge_query_value!(expanded, pair[0], pair[1])
          else
            merge_query_value!(expanded, key, val)
          end
        end
      when Array
        value.map { |element| expand_bracketed_keys(element) }
      when WebMock::Matchers::HashArgumentMatcher
        value.dup.tap do |matcher|
          matcher.instance_variable_set(:@expected, expand_bracketed_keys(value.expected))
        end
      else
        value
      end
    end

    # The base name and nested value of a bracketed key, or nil when the
    # key has no brackets. "a[]" appends to an Array, as in a query.
    def bracketed_key_pair(key, value)
      return unless key.is_a?(String)
      match = key.match(/\A([^\[\]]+)((?:\[[^\[\]]*\])+)\z/)
      return unless match
      segments = match[2].scan(/\[([^\[\]]*)\]/).flatten
      nested = segments.reverse.inject(value) do |val, segment|
        segment.empty? ? [val] : BracketedHash[segment => val]
      end
      [match[1], nested]
    end

    def merge_query_value!(hash, key, value)
      hash[key] = hash.key?(key) ? merge_query_values(hash[key], value) : value
    end

    # Deep-merges two expected values for the same parameter. An Array
    # and an indexed Hash merge by index; anything else is replaced by
    # the later value, as with Hash#merge.
    def merge_query_values(earlier, later)
      if earlier.is_a?(Hash) && later.is_a?(Hash)
        merged = (earlier.is_a?(BracketedHash) || later.is_a?(BracketedHash)) ? BracketedHash.new : {}
        earlier.each { |key, value| merge_query_value!(merged, key, value) }
        later.each { |key, value| merge_query_value!(merged, key, value) }
        merged
      elsif earlier.is_a?(Array) && later.is_a?(Array)
        earlier + later
      elsif earlier.is_a?(Array) && WebMock::Util::QueryMapper.indexed_hash?(later)
        merge_query_values(indexed_hash_for(earlier), later)
      elsif WebMock::Util::QueryMapper.indexed_hash?(earlier) && later.is_a?(Array)
        merge_query_values(earlier, indexed_hash_for(later))
      else
        later
      end
    end

    def indexed_hash_for(array)
      array.each_with_index.with_object(BracketedHash.new) do |(value, index), hash|
        hash[index.to_s] = value
      end
    end

    # Whether an expected query holds an Array or an indexed Hash, which
    # a URI string cannot describe without choosing between street[]=
    # and street[0]=, so such a query is compared as values instead of
    # being folded into the URI.
    def array_or_indexed_query?(value)
      case value
      when Array then true
      when Hash
        WebMock::Util::QueryMapper.indexed_hash?(value) ||
          value.each_value.any? { |val| array_or_indexed_query?(val) }
      else
        false
      end
    end

    # With :flat_array the values are pairs in the order given, so both
    # sides are sorted, as the queries of normalized URIs are. Adapters
    # pass normalized URIs, but a signature can be given any URI.
    def sorted_query_values(values)
      values.is_a?(Array) ? WebMock::Util::URI.sort_query_values(values) : values
    end
  end

  class URICallablePattern  < URIPattern
    ANY_URI = ->(_uri) { true }

    def matches_for_body_diff?(uri)
      @pattern.equal?(ANY_URI) && super
    end

    # A lambda can't be written as Ruby source, so it is shown in quotes, as
    # before.
    def to_snippet
      "\"#{pattern_inspect}\""
    end

    private

    def pattern_matches?(uri)
      @pattern.call(uri)
    end
  end

  class URIRegexpPattern  < URIPattern
    private

    def pattern_matches?(uri)
      WebMock::Util::URI.variations_of_uri_as_strings(uri).any? { |u| u.match(@pattern) }
    end
  end

  class URIAddressablePattern  < URIPattern
    def add_query_params(query_params)
      super(query_params)
      # With query params, the template is matched against the URI without its
      # query, so a literal query in the template can never match.
      if @query_params.is_a?(WebMock::Matchers::AnyArgMatcher) && @pattern.pattern.gsub(/\{[^}]*\}/, '').include?('?')
        raise_any_query_with_uri_query
      end
      @@add_query_params_warned ||= false
      if not @@add_query_params_warned
        @@add_query_params_warned = true
        warn "WebMock warning: ignoring query params in RFC 6570 template and checking them with WebMock"
      end
    end

    def to_snippet
      "Addressable::Template.new(#{pattern_inspect})"
    end

    private

    def pattern_matches?(uri)
      if @query_params.nil?
        # Let Addressable check the whole URI
        matches_with_variations?(uri)
      else
        # WebMock checks the query, Addressable checks everything else
        matches_with_variations?(uri.omit(:query))
      end
    end

    def pattern_inspect
      @pattern.pattern.inspect
    end

    def matches_with_variations?(uri)
      pattern = without_literal_fragment(@pattern.pattern)
      template =
        begin
          Addressable::Template.new(WebMock::Util::URI.heuristic_parse(pattern))
        rescue Addressable::URI::InvalidURIError
          Addressable::Template.new(pattern)
        end
      variations = WebMock::Util::URI.variations_of_uri_as_strings(uri)
      # Normalized URIs decode reserved characters such as ":", "/" and "=" in
      # the query, while RFC 6570 query expansion expects them encoded. The
      # strict variations keep the path as normalized, since decoding it
      # could turn an encoded "/" or "?" into a different path.
      # Encoding can only change a query with other characters than these,
      # or with a second "=" in a pair.
      strict_query = uri.query && uri.query.match?(/[^A-Za-z0-9\-._~%=&]|=[^&]*=/) && strictly_encoded_query(uri.query)
      if strict_query && strict_query != uri.query
        suffix = "?#{strict_query}#{"##{uri.fragment}" if uri.fragment}"
        base = uri.omit(:query, :fragment)
        bases = [base]
        bases << base.omit(:port) if base.port == Addressable::URI.port_mapping[base.scheme]
        variations = (variations + bases.map { |b| "#{b}#{suffix}" }).uniq
      end
      variations.any? { |u|
        template_matches_uri?(template, u)
      }
    end

    def strictly_encoded_query(query)
      query.split("&").map { |pair|
        pair.split("=", 2).map { |part|
          Addressable::URI.encode_component(
            Addressable::URI.unencode_component(part),
            Addressable::URI::CharacterClasses::UNRESERVED
          )
        }.join("=")
      }.join("&")
    end

    # A fragment is never sent in an HTTP request and is dropped from
    # request URIs, so a literal fragment in a template can never match
    # and is dropped too. A `{#fragment}` expression is kept: it still
    # matches a URI without a fragment. An encoded `%23` is not a `#`
    # and is preserved.
    def without_literal_fragment(pattern)
      depth = 0
      pattern.each_char.with_index do |char, index|
        case char
        when "{" then depth += 1
        when "}" then depth -= 1 if depth.positive?
        when "#"
          return pattern[0...index] if depth.zero?
        end
      end
      pattern
    end

    def template_matches_uri?(template, uri)
      template.match(uri)
    rescue Addressable::URI::InvalidURIError
      false
    end
  end

  class URIStringPattern < URIPattern
    def add_query_params(query_params)
      # A query hash with a matcher, kept from an earlier call.
      earlier = @query_params if @query_params.is_a?(Hash)
      super
      if @query_params.is_a?(Hash) || @query_params.is_a?(String)
        query_hash = {}
        [WebMock::Util::QueryMapper.query_to_values(@pattern.query, notation: Config.instance.query_values_notation, preserve_indexes: true) || {},
         earlier || {}, @query_params].each do |values|
          values.each { |key, value| merge_query_value!(query_hash, key, value) }
        end
        if WebMock::Util::ValuesStringifier.includes_query_matcher?(query_hash) ||
            (subscript_notation? && array_or_indexed_query?(query_hash))
          # A matcher can't be written into the URI, so the whole query is
          # compared on its own.
          @pattern.query = nil
          @query_params = query_hash
        else
          @pattern.query = WebMock::Util::QueryMapper.values_to_query(query_hash, notation: WebMock::Config.instance.query_values_notation)
          @query_params = nil
        end
      elsif @query_params.is_a?(WebMock::Matchers::AnyArgMatcher) && (@pattern.query || earlier)
        # The URI is then compared without its query, so it could never match.
        raise_any_query_with_uri_query
      end
    end

    def to_snippet
      "\"#{pattern_inspect}\""
    end

    # Whether the URI matches apart from its query, for failure message
    # hints, which must not run matchers given for the query.
    def matches_without_query?(uri)
      @pattern.is_a?(Addressable::URI) && uri.omit(:query) === @pattern.omit(:query)
    end

    private

    def pattern_matches?(uri)
      if @pattern.is_a?(Addressable::URI)
        if @query_params
          uri.omit(:query) === @pattern
        else
          uri === @pattern
        end
      else
        false
      end
    end

    def query_params_for_snippet
      Hash === @query_params ? split_repeated_query_params.last : @query_params
    end

    def pattern_inspect
      uri = @pattern
      # In a stub combining a literal URI and a query matcher, keep repeated
      # keys in the URI. A Ruby Hash cannot describe them in the snippet.
      if Hash === @query_params
        repeated = split_repeated_query_params.first
        unless repeated.empty?
          uri = uri.dup
          uri.query = WebMock::Util::QueryMapper.values_to_query(repeated)
        end
      end
      WebMock::Util::URI.strip_default_port_from_uri_string(uri.to_s)
    end

    # The repeated bare keys and the remaining fields of a query hash.
    def split_repeated_query_params
      @query_params.partition { |_, v| WebMock::Util::QueryMapper::RepeatedValues === v }.map(&:to_h)
    end
  end


  class BodyPattern
    include RSpecMatcherDetector

    # A String body that isn't valid UTF-8, such as an uploaded file, can't
    # be a URL encoded form, so it isn't parsed as one.
    def self.form_parseable?(body)
      return true unless body.is_a?(String)
      return true if body.ascii_only?

      body = body.dup.force_encoding(Encoding::UTF_8) unless body.encoding == Encoding::UTF_8
      body.valid_encoding?
    end

    # Kept so existing references to the constant still resolve.
    BODY_FORMATS = WebMock::Util::ContentType::BODY_FORMATS

    attr_reader :pattern

    def initialize(pattern)
      @pattern = pattern.is_a?(Hash) ? normalize_hash(pattern) : webmock_hash_matcher(pattern)
      @pattern = stringify_symbols(@pattern) if parses_body?
    end

    # True for a hash, an array, hash_including or hash_excluding, which
    # match the body as parsed for its content type, such as JSON, unless
    # they match any body, as {} does.
    def parses_body?
      @pattern.is_a?(Hash) || @pattern.is_a?(Array) || @pattern.is_a?(WebMock::Matchers::HashArgumentMatcher)
    end

    def matches?(body, content_type = "", serialized_body = nil)
      if serialized_body
        case @pattern
        when String, Regexp, Hash, Array, WebMock::Matchers::HashArgumentMatcher, nil
          body = serialized_body
        end
      end

      # WebMock can't parse a multipart body yet, or match one recorded
      # without its content, such as a form containing a pipe. Other patterns get
      # the raw body. The check is on the raw content type, so hash patterns
      # still match mixed case multipart content types, as before.
      if (parses_body? || NilClass === body) && multipart?(content_type)
        raise ArgumentError, "WebMock could not record this multipart body to match against" if NilClass === body
        raise ArgumentError, "WebMock does not support matching body for multipart/form-data requests yet :("
      end

      if (@pattern).is_a?(Hash)
        return true if @pattern.empty?
        matching_body_hashes?(body_as_hash(body, content_type), @pattern, content_type)
      elsif (@pattern).is_a?(Array)
        matching_body_array?(body_as_hash(body, content_type), @pattern, content_type)
      elsif (@pattern).is_a?(WebMock::Matchers::HashArgumentMatcher)
        matching_values(body_as_hash(body, content_type), @pattern, content_type)
      else
        empty_string?(@pattern) && empty_string?(body) ||
          @pattern == body ||
          multipart_bytes_equal?(body, content_type) ||
          pattern_matches?(body)
      end
    end

    def to_s
      @pattern.inspect
    end

    private

    # A multipart body can hold a binary file, and its encoding can differ
    # from the pattern's, so a string is compared with it as bytes. Multipart
    # bodies didn't match any pattern before, so other bodies are compared
    # as they were.
    def multipart_bytes_equal?(body, content_type)
      String === @pattern && String === body && multipart?(content_type) && @pattern.b == body.b
    end

    # Ruby can't match a regexp against a body that isn't valid in its
    # encoding, or a regexp with non ASCII text against binary bytes, as in
    # a multipart upload of a binary file. Such a body is matched as bytes
    # by a regexp for bytes, and otherwise as UTF-8 text with the invalid
    # bytes replaced, which keeps the text around them, such as a filename.
    def pattern_matches?(body)
      @pattern === body
    rescue ArgumentError, Encoding::CompatibilityError
      raise unless Regexp === @pattern && String === body &&
        (!body.valid_encoding? || body.encoding == Encoding::BINARY)

      text = body.b
      text = text.force_encoding(Encoding::UTF_8).scrub unless @pattern.encoding == Encoding::BINARY
      begin
        @pattern === text
      rescue Encoding::CompatibilityError
        false
      end
    end

    def body_as_hash(body, content_type)
      return if body.nil?

      case WebMock::Util::ContentType.body_format(content_type)
      when :json then
        WebMock::Util::Parsers::JSON.parse(body)
      when :xml then
        WebMock::Util::Parsers::XML.parse(body)
      else
        # A body that isn't valid UTF-8, such as an uploaded file, can't be
        # a URL encoded form, so it doesn't match a hash.
        return unless self.class.form_parseable?(body)
        WebMock::Util::QueryMapper.query_to_values(body, notation: Config.instance.query_values_notation, preserve_repeated: false)
      end
    rescue WebMock::Util::Parsers::ParseError
      nil
    end

    # Checked on the raw value, as in earlier versions, so mixed case
    # content types aren't multipart here.
    def multipart?(content_type)
      content_type =~ %r{^multipart/form-data}
    end

    # Compare two hashes for equality
    #
    # For two hashes to match they must have the same length and all
    # values must match when compared using `#===`.
    #
    # The following hashes are examples of matches:
    #
    #     {a: /\d+/} and {a: '123'}
    #
    #     {a: '123'} and {a: '123'}
    #
    #     {a: {b: /\d+/}} and {a: {b: '123'}}
    #
    #     {a: {b: 'wow'}} and {a: {b: 'wow'}}
    #
    # @param [Hash] query_parameters typically the result of parsing
    #   JSON, XML or URL encoded parameters.
    #
    # @param [Hash] pattern which contains keys with a string, hash or
    #   regular expression value to use for comparison.
    #
    # @return [Boolean] true if the paramaters match the comparison
    #   hash, false if not.
    def matching_body_hashes?(query_parameters, pattern, content_type)
      return false unless query_parameters.is_a?(Hash)
      return false unless query_parameters.keys.sort == pattern.keys.sort

      query_parameters.all? do |key, actual|
        expected = pattern[key]
        matching_values(actual, expected, content_type)
      end
    end

    def matching_body_array?(query_parameters, pattern, content_type)
      return false unless query_parameters.is_a?(Array)
      return false unless query_parameters.length == pattern.length

      query_parameters.each_with_index do |actual, index|
        expected = pattern[index]
        return false unless matching_values(actual, expected, content_type)
      end

      true
    end

    def matching_values(actual, expected, content_type)
      return matching_body_hashes?(actual, expected, content_type) if actual.is_a?(Hash) && expected.is_a?(Hash)
      return matching_body_array?(actual, expected, content_type) if actual.is_a?(Array) && expected.is_a?(Array)

      expected = WebMock::Util::ValuesStringifier.stringify_query_values(expected) if WebMock::Util::ContentType.url_encoded?(content_type)
      expected === actual
    end

    def empty_string?(string)
      string.nil? || string == ""
    end

    def normalize_hash(hash)
      Hash[WebMock::Util::HashKeysStringifier.stringify_keys!(hash, deep: true).sort]
    end

    # A parsed body never has symbols, a symbol is sent as a string.
    def stringify_symbols(value)
      case value
      when Symbol then value.to_s
      when Hash then value.transform_values { |v| stringify_symbols(v) }
      when Array then value.map { |v| stringify_symbols(v) }
      when WebMock::Matchers::HashArgumentMatcher
        # A copy, so a subclass keeps its own constructor and state.
        value.dup.tap do |matcher|
          matcher.instance_variable_set(:@expected, stringify_symbols(value.expected))
        end
      else stringify_rspec_matcher_symbols(value)
      end
    end

    # RSpec's nested hash and array matchers stay RSpec matchers. One without
    # symbols is kept as it is.
    def stringify_rspec_matcher_symbols(matcher)
      return matcher unless rSpecHashMatcher?(matcher) || rSpecArrayMatcher?(matcher)

      name = matcher.instance_variable_defined?(:@expected) ? :@expected : :@unexpected
      expected = matcher.instance_variable_get(name)
      converted = stringify_symbols(expected)
      converted == expected ? matcher : matcher.class.new(converted)
    end
  end

  class HeadersPattern
    include RSpecMatcherDetector

    PLAIN_VALUES = [String, Symbol, Numeric, NilClass, TrueClass, FalseClass].freeze
    private_constant :PLAIN_VALUES

    def initialize(pattern)
      matcher = webmock_hash_matcher(pattern)
      @pattern = if WebMock::Matchers::HashArgumentMatcher === matcher
        matcher.class.new(normalize_matcher_headers(matcher))
      else
        WebMock::Util::Headers.normalize_headers(pattern) || {}
      end
    end

    def matches_request?(request)
      headers = request.headers
      # set_form supplies the bare media type. Keep matching stubs written
      # for it while exposing the actual boundary to matchers that ask for it.
      if request.respond_to?(:multipart_form_content_type) && (media_type = request.multipart_form_content_type)
        values = hash_matcher? ? expected_headers(@pattern) : @pattern
        expected = values['Content-Type']
        matches_media_type = case expected
        when String then expected == media_type
        when Regexp then expected.instance_of?(Regexp) && expected.match?(media_type)
        end
        if matches_media_type
          headers = headers.merge('Content-Type' => media_type)
        end
      end
      matches?(headers)
    end

    def matches?(headers)
      return @pattern == (headers || {}) if hash_matcher?

      if empty_headers?(@pattern)
        empty_headers?(headers)
      else
        return false if empty_headers?(headers)
        @pattern.each do |key, value|
          return false unless headers.has_key?(key) && value === headers[key]
        end
        true
      end
    end

    def to_s
      return matcher_to_s if hash_matcher?

      WebMock::Util::Headers.sorted_headers_string(@pattern)
    end

    def pp_to_s
      return matcher_to_s if hash_matcher?

      WebMock::Util::Headers.pp_headers_string(@pattern)
    end

    private

    def hash_matcher?
      WebMock::Matchers::HashArgumentMatcher === @pattern
    end

    def expected_headers(matcher)
      matcher.instance_variable_get(:@expected)
    end

    # The expected headers of hash_including or hash_excluding, with names
    # normalized as for a plain hash, so they compare with the request's
    # headers. Values compared as text are normalized as in a plain hash.
    def normalize_matcher_headers(matcher)
      matcher.original_expected.each_with_object({}) do |(name, value), headers|
        if Array === value && !value.all? { |element| text_value?(element) }
          raise ArgumentError, "Headers given as hash_including or hash_excluding can't have " \
                               "matchers in an array of values, as given for #{name}"
        elsif Array === value || text_value?(value)
          headers.update(WebMock::Util::Headers.normalize_headers(name => value))
        else
          headers[WebMock::Util::Headers.normalize_name(name)] = value
        end
      end
    end

    # Strings, symbols and numbers are compared as text, as in a plain hash,
    # and so is any value that doesn't define its own ===, such as a URI or
    # a Time. A regexp, a class, a range, a lambda or a matcher, which
    # define ===, are compared with ===. A BasicObject can only be a custom
    # matcher.
    def text_value?(value)
      return false unless ::Kernel === value
      return true if PLAIN_VALUES.any? { |type| type === value }
      return false if any_arg_matcher?(value)

      ::Kernel.instance_method(:method).bind_call(value, :===).owner == ::Kernel
    end

    # A header given without a value is listed by name, as hash_including
    # takes it. A matcher is shown by its description, or by inspect only
    # for types whose inspect shows no state, since a matcher's inspect can
    # include a value it saw in an earlier request, such as an
    # Authorization header.
    def matcher_to_s
      name = WebMock::Matchers::HashIncludingMatcher === @pattern ? "hash_including" : "hash_excluding"
      without_value, with_value = expected_headers(@pattern).partition { |_header, value| any_arg_matcher?(value) }
      arguments = without_value.map { |header, _value| header.inspect }
      if with_value.any? || without_value.empty?
        arguments << "{#{with_value.map { |header, value| "#{header.inspect} => #{value_to_s(value)}" }.join(", ")}}"
      end
      "#{name}(#{arguments.join(", ")})"
    end

    def value_to_s(value)
      return "a custom matcher" unless ::Kernel === value

      described = begin
        value.description if value.respond_to?(:description)
      rescue StandardError, NotImplementedError
        nil
      end
      return described if String === described

      case value
      when String, Array, Regexp, Module, Range, Proc then value.inspect
      else "#<#{value.class.name || "custom matcher"}>"
      end
    end

    def empty_headers?(headers)
      headers.nil? || headers == {}
    end
  end

  class ProxyPattern
    def initialize(pattern)
      @pattern = String === pattern ? pattern.dup.freeze : pattern
      @fields = case pattern
      when Hash
        unknown = pattern.keys.map(&:to_s) - Util::Proxy::FIELDS
        raise ArgumentError, "Unknown proxy field: #{unknown.first}" unless unknown.empty?
        Util::Proxy.fields(pattern)
      when String
        fields = Util::Proxy.parse(pattern)
        raise ArgumentError, "Expected a proxy URL with a host" unless fields && fields["host"]
        fields
      when Regexp, nil then nil
      else raise ArgumentError, "Expected proxy to be a URL, a Hash, a Regexp or nil"
      end
    end

    def matches_for_diagnostics?(request)
      return false if request.proxy_unsupported_by
      # A hash field can be an arbitrary matcher. Reporting a failure must
      # not run its comparison a second time.
      return false if @fields && !@fields.values.all? { |v| v.instance_of?(String) || v.instance_of?(Integer) || NilClass === v }
      return false if Regexp === @pattern && !@pattern.instance_of?(Regexp)
      matches?(request)
    end

    def matches?(request)
      if request.proxy_unsupported_by
        raise ArgumentError, "WebMock cannot match proxy: with #{request.proxy_unsupported_by}. " \
          "Proxy matching is supported by Net::HTTP, Excon, Patron, Curb and Typhoeus."
      end

      proxy = request.proxy
      return proxy.nil? if @pattern.nil?
      return false unless proxy && proxy["host"]
      return @pattern.match?(Util::Proxy.url(proxy)) if Regexp === @pattern

      @fields.all? do |key, value|
        actual = key == "scheme" ? proxy.fetch(key, "http") : proxy[key]
        value === actual
      end
    end

    def to_s
      if Hash === @pattern || (@fields && (@fields.key?("username") || @fields.key?("password")))
        Util::Proxy.redacted(@fields).inspect
      else
        @pattern.inspect
      end
    end
  end

end
