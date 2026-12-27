# frozen_string_literal: true

require "pathname"

module WebMock

  class ResponseFactory
    def self.response_for(options)
      if options.respond_to?(:call)
        WebMock::DynamicResponse.new(options)
      else
        WebMock::Response.new(options)
      end
    end
  end

  class Response
    def initialize(options = {})
      case options
      when IO, StringIO
        self.options = read_raw_response(options)
      when String
        self.options = read_raw_response(StringIO.new(options))
      else
        self.options = options
      end
    end

    def headers
      @headers
    end

    def headers=(headers)
      @headers = headers
      if @headers && !@headers.is_a?(Proc)
        @headers = Util::Headers.normalize_response_headers(@headers)
      end
    end

    def body
      if @body_chunks && !@body
        @joined_chunks = @body_chunks.join('').force_encoding(Encoding::BINARY).freeze
        @body = @joined_chunks.dup
      end
      @body || String.new("")
    end

    def body_chunks
      # An after_request callback can edit the buffered body in place.
      # Once its contents change, its original chunk boundaries no longer apply.
      return [@body] if @joined_chunks && @body != @joined_chunks
      @body_chunks
    end

    def body_chunks_permitted?(method)
      code = status[0].to_i
      method.to_s.downcase != 'head' && code >= 200 && ![204, 205, 304].include?(code)
    end

    def initialize_copy(original)
      super
      @body = @body.dup if @joined_chunks
    end

    def body=(body)
      @body_chunks = @joined_chunks = nil
      @body = body
      assert_valid_body!
      stringify_body!
    end

    def status
      @status || [200, ""]
    end

    def status=(status)
      @status = if status.is_a?(Integer)
        [status, ""]
      elsif status_code?(status)
        # A string such as "201" would reach clients as the code "2"
        [status.to_i, ""]
      else
        # nil and false give the default status, as before.
        check_status(status) unless status.nil? || status == false || status.is_a?(Proc)
        status
      end
    end

    def exception
      @exception
    end

    def exception=(exception)
      @exception = case exception
      when String then StandardError.new(exception)
      when Class then exception.new('Exception from WebMock')
      when Exception, Proc then exception
      end
    end

    def raise_error_if_any
      raise @exception if @exception
    end

    def should_timeout
      @should_timeout == true
    end

    def options=(options)
      options = WebMock::Util::HashKeysStringifier.stringify_keys!(options)
      HashValidator.new(options).validate_keys('headers', 'status', 'body', 'body_chunks', 'exception', 'should_timeout')
      if options.key?('body_chunks') && options.key?('body')
        raise ArgumentError, "A stubbed response cannot have both body and body_chunks"
      end
      self.headers = options['headers']
      self.status = options['status']
      if options.key?('body_chunks')
        self.body_chunks = options['body_chunks']
      else
        self.body = options['body']
      end
      self.exception = options['exception']
      @should_timeout = options['should_timeout']
    end

    def evaluate(request_signature)
      self.body = @body.call(request_signature) if @body.is_a?(Proc)
      self.headers = @headers.call(request_signature) if @headers.is_a?(Proc)
      self.status = @status.call(request_signature) if @status.is_a?(Proc)
      @should_timeout = @should_timeout.call(request_signature) if @should_timeout.is_a?(Proc)
      self.exception = @exception.call(request_signature) if @exception.is_a?(Proc)
      self
    end

    def ==(other)
      chunks = body_chunks
      other_chunks = other.body_chunks if other.respond_to?(:body_chunks)
      same_body = (chunks || other_chunks) ? chunks == other_chunks : body == other.body
      same_body &&
        self.headers === other.headers &&
        self.status == other.status &&
        self.exception == other.exception &&
        self.should_timeout == other.should_timeout
    end

    private

    def body_chunks=(chunks)
      unless chunks.is_a?(Array) && chunks.all? { |chunk| chunk.is_a?(String) }
        raise ArgumentError, "body_chunks must be an array of strings"
      end
      @body = @joined_chunks = nil
      @body_chunks = chunks.map { |chunk| chunk.b.freeze }.freeze
    end

    WARNED_STATUSES = {}
    private_constant :WARNED_STATUSES

    def status_code?(value)
      value.is_a?(String) && value.match?(/\A\d+\z/)
    end

    # A Symbol, a String that isn't digits or a Float, given as the status or
    # as the code of a pair, reaches clients as a broken status, so it is
    # deprecated. Anything else is kept as given, as before, since some
    # clients read other values, such as an Enumerator, as they should.
    def check_status(status)
      code = status.is_a?(Array) ? status.first : status
      return unless code.is_a?(Symbol) || code.is_a?(String) || code.is_a?(Float)
      return if status_code?(code)

      key = status.inspect
      return if WARNED_STATUSES[key]
      WARNED_STATUSES[key] = true
      rack_hint = code.is_a?(Symbol) ? ", or Rack::Utils.status_code(#{code.inspect}) in a Rack app" : ""
      WebMock::Deprecation.warning(
        "status #{key} is not an HTTP status code, so HTTP clients get a broken status from it. " \
        "Use a number such as 200#{rack_hint}. A future major version of WebMock will raise ArgumentError for it."
      )
    end

    def stringify_body!
      if @body.is_a?(IO) || @body.is_a?(Pathname)
        io = @body
        @body = io.read
        io.close if io.respond_to?(:close)
      end
    end

    def assert_valid_body!
      valid_types = [Proc, IO, Pathname, String, Array]
      return if @body.nil?
      return if valid_types.any? { |c| @body.is_a?(c) }

      if @body.is_a?(Hash)
        raise InvalidBody, "must be one of: #{valid_types}, but you've used a #{@body.class}. " \
          "Please convert it by calling .to_json .to_xml, or otherwise convert it to a string."
      else
        raise InvalidBody, "must be one of: #{valid_types}. '#{@body.class}' given."
      end
    end

    def read_raw_response(io)
      socket = ::Net::BufferedIO.new(io)
      response = read_raw_status_and_headers(socket, socket.readuntil("\n"))
      # curl also writes the interim responses, such as 100 Continue, that
      # come before the final one. 101 Switching Protocols is a final one.
      while response.is_a?(::Net::HTTPInformation) && response.code != "101"
        status_line = socket.readuntil("\n", true)
        break if status_line.empty? # nothing else was recorded
        response = read_raw_status_and_headers(socket, status_line)
      end
      transfer_encoding = response.delete('transfer-encoding') #chunks were already read by curl
      response.reading_body(socket, true) {}

      options = {}
      options[:headers] = {}
      # Each Set-Cookie line is a cookie of its own, and a cookie such as one
      # with Expires=Wed, 21 Oct 2026 can't be split back out of joined ones.
      response.each_header do |name, value|
        options[:headers][name] = name == "set-cookie" ? response.get_fields(name) : value
      end
      options[:headers]['transfer-encoding'] = transfer_encoding if transfer_encoding
      options[:body] = response.read_body
      options[:status] = [response.code.to_i, response.message]
      options
    ensure
      socket.close
    end

    def read_raw_status_and_headers(socket, status_line)
      status_line = status_line.sub(%r{\AHTTP/([23]) }, 'HTTP/\1.0 ')
      response = ::Net::HTTPResponse.read_new(::Net::BufferedIO.new(StringIO.new(status_line + "\r\n")))
      ::Net::HTTPResponse.send(:each_response_header, socket) { |key, value| response.add_field(key, value) }
      response
    end

    InvalidBody = Class.new(StandardError)

  end

  class DynamicResponse < Response
    attr_accessor :responder

    def initialize(responder)
      @responder = responder
    end

    def evaluate(request_signature)
      options = @responder.call(request_signature)
      Response.new(options)
    end
  end
end
