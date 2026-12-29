# frozen_string_literal: true

module WebMock

  class RequestSignature

    attr_accessor :uri, :body
    attr_reader :method, :headers, :serialized_body, :multipart_form_content_type, :proxy, :proxy_unsupported_by

    def initialize(method, uri, options = {})
      self.method = method
      self.uri = if uri.is_a?(Addressable::URI)
                   # Some adapters report the effective URL with its
                   # fragment, which is not part of the request. Drop it
                   # without mutating the caller's URI.
                   uri.fragment ? uri.dup.tap { |copy| copy.fragment = nil } : uri
                 else
                   WebMock::Util::URI.normalize_uri(uri)
                 end
      @serialized_body = options[:serialized_body]
      @multipart_form_content_type = options[:multipart_form_content_type]&.freeze
      assign_options(options)
    end

    def selenium_user_agent?
      agent = headers && headers['User-Agent']
      agent.is_a?(String) && agent.encoding.ascii_compatible? && agent.start_with?('selenium/')
    end

    def to_s
      string = "#{self.method.to_s.upcase}".dup
      string << " #{WebMock::Util::URI.strip_default_port_from_uri_string(self.uri.to_s)}"
      # In UTF-8, so a binary body and a UTF-8 header, or a UTF-16 body,
      # can be joined into the message.
      if @multipart_form_content_type && String === body && body.bytesize > 1024
        string << " with multipart body (#{body.bytesize} bytes)"
      elsif body && body.to_s != ''
        string << " with body '#{WebMock::Util::MessageString.utf8(body)}'"
      end
      if headers && !headers.empty?
        string << " with headers #{WebMock::Util::MessageString.utf8(WebMock::Util::Headers.sorted_headers_string(headers))}"
      end
      if proxy
        string << (proxy["host"] ? " with proxy #{Util::Proxy.redacted(proxy).inspect}" : " with an unrecognized proxy address")
      end
      string
    end

    # Build a signature for history while preserving the original client
    # objects for stub matchers and callbacks. Keep nested form structure.
    def with_body_values(&block)
      self.class.new(method, uri, body: map_body_values(body, &block), headers: headers,
        proxy: proxy, proxy_unsupported_by: proxy_unsupported_by)
    end

    # Keep the native upload available to custom matchers and callbacks while
    # allowing string and structured body patterns to match its contents.
    def with_upload_body(upload)
      self.class.new(method, uri, body: upload, headers: headers, serialized_body: body,
        proxy: proxy, proxy_unsupported_by: proxy_unsupported_by)
    end

    # A copy that shares no mutable state with the original.
    def initialize_copy(original)
      super
      @uri = @uri.dup
      @body = map_body_values(@body, &:dup)
      @serialized_body = @serialized_body&.dup
      @headers = @headers&.transform_values { |value| value.is_a?(Array) ? value.map(&:dup) : value.dup }
    end

    def method=(method)
      @method = method.to_sym.downcase
    end

    def headers=(headers)
      @headers = WebMock::Util::Headers.normalize_headers(headers)
    end

    def hash
      [method, uri, body, headers, multipart_form_content_type, proxy, proxy_unsupported_by].hash
    end

    def eql?(other)
      other.is_a?(RequestSignature) &&
        method == other.method && uri.eql?(other.uri) &&
        body.eql?(other.body) && headers.eql?(other.headers) &&
        multipart_form_content_type == other.multipart_form_content_type &&
        proxy == other.proxy && proxy_unsupported_by == other.proxy_unsupported_by
    end
    alias == eql?

    # A request can carry Content-Type more than once, in which case the
    # normalized header value is an Array. Use its first value.
    def content_type
      Array(headers&.fetch('Content-Type', nil)).first
    end

    def url_encoded?
      WebMock::Util::ContentType.url_encoded?(content_type)
    end

    def json_headers?
      WebMock::Util::ContentType.body_format(content_type) == :json
    end

    private

    def map_body_values(body, &block)
      case body
      when Array
        body.map { |item| map_body_values(item, &block) }
      when Hash
        body.each_with_object({}) do |(key, value), copy|
          copy[map_body_values(key, &block)] = map_body_values(value, &block)
        end
      else
        yield body
      end
    end

    def assign_options(options)
      self.body = options[:body] if options.has_key?(:body)
      self.headers = options[:headers] if options.has_key?(:headers)
      if options[:proxy]
        @proxy = Util::Proxy.parse(options[:proxy]) || {}
        @proxy.delete("scheme") if @proxy["scheme"] == "http"
        @proxy.freeze
      end
      @proxy_unsupported_by = options.fetch(:proxy_unsupported_by) { "this HTTP library" unless options.key?(:proxy) }
    end

  end

end
