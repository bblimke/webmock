# frozen_string_literal: true

begin
  require 'em-http-request'
rescue LoadError
  # em-http-request not found
end

if defined?(EventMachine::HttpClient)
  module WebMock
    module HttpLibAdapters
      class EmHttpRequestAdapter < HttpLibAdapter
        adapter_for :em_http_request

        OriginalHttpClient = EventMachine::HttpClient unless const_defined?(:OriginalHttpClient)
        OriginalHttpConnection = EventMachine::HttpConnection unless const_defined?(:OriginalHttpConnection)

        def self.enable!
          EventMachine.send(:remove_const, :HttpConnection)
          EventMachine.send(:const_set, :HttpConnection, EventMachine::WebMockHttpConnection)
          EventMachine.send(:remove_const, :HttpClient)
          EventMachine.send(:const_set, :HttpClient, EventMachine::WebMockHttpClient)
        end

        def self.disable!
          EventMachine.send(:remove_const, :HttpConnection)
          EventMachine.send(:const_set, :HttpConnection, OriginalHttpConnection)
          EventMachine.send(:remove_const, :HttpClient)
          EventMachine.send(:const_set, :HttpClient, OriginalHttpClient)
        end
      end
    end
  end

  module EventMachine
    if defined?(Synchrony) && HTTPMethods.instance_methods.include?(:aget)
      # have to make the callbacks fire on the next tick in order
      # to avoid the dreaded "double resume" exception
      module HTTPMethods
        %w[get head post delete put].each do |type|
          class_eval %[
            def #{type}(options = {}, &blk)
              f = Fiber.current

               conn = setup_request(:#{type}, options, &blk)
               conn.callback { EM.next_tick { f.resume(conn) } }
               conn.errback  { EM.next_tick { f.resume(conn) } }

               Fiber.yield
            end
          ]
        end
      end
    end

    class WebMockHttpConnection < HttpConnection
      def activate_connection(client)
        request_signature = client.request_signature

        if client.stubbed_webmock_response
          post_init
          setup_stub_connection
          finalize_request(client)
          @conn.set_deferred_status :succeeded
        elsif WebMock.net_connect_allowed_for_request?(request_signature)
          @stubbed_connection = false
          super
        else
          raise WebMock::NetConnectNotAllowedError.new(request_signature)
        end
      end

      # em-http-request 1.0.x sets the new URI on the client itself, passes only
      # the client, and always waits for the connection to close.
      def redirect(client, *location)
        if location.any? && client.req.keepalive && @stubbed_connection
          old_location = client.req.uri
          resolved = client.req.set_uri(*location)

          if old_location.origin != resolved.origin
            conn = HttpConnection.new
            client.conn = conn
            conn.connopts = connection_options_for(resolved)
            conn.uri = client.req.uri
            conn.activate_connection(client)
          elsif client.stubbed_webmock_response
            @clients.push client
            client.connection_completed
          elsif WebMock.net_connect_allowed_for_request?(client.request_signature)
            @clients.push client
            connect_real_for_redirect(client)
          else
            raise WebMock::NetConnectNotAllowedError.new(client.request_signature)
          end
        else
          super
        end
      end

      def unbind(reason = nil)
        unless @stubbed_connection
          clients = @clients.dup
          @clients.clear
          clients.each { |c| c.unbind(reason) }
        end

        if r = @pending.shift
          r.reset!
          @p.reset!

          request_signature = r.request_signature

          if r.stubbed_webmock_response
            @clients.push r
            setup_stub_connection
            @conn.callback { r.connection_completed }
            @conn.set_deferred_status :succeeded
          elsif WebMock.net_connect_allowed_for_request?(request_signature)
            @clients.push r
            if @stubbed_connection
              connect_real_for_redirect(r)
            else
              reconnect_for_redirect(r)
            end
          else
            @deferred = true
            @conn.close_connection unless @stubbed_connection
            raise WebMock::NetConnectNotAllowedError.new(request_signature)
          end
        else
          @deferred = true
          @conn.close_connection unless @stubbed_connection
        end
      end

      def stubbed_connection?
        !!@stubbed_connection
      end

      def pending_redirects?
        defined?(@pending) && !@pending.empty?
      end

      def clear_pending_redirects
        @pending.clear if defined?(@pending)
      end

      def drop_client
        @clients.shift
      end

      private

      def setup_stub_connection
        @stubbed_connection = true
        conn = HttpStubConnection.new rand(10000)

        @deferred = false
        @conn = conn

        conn.parent = self
        conn.pending_connect_timeout = @connopts.connect_timeout
        conn.comm_inactivity_timeout = @connopts.inactivity_timeout
      end

      def connect_real_for_redirect(client)
        @connopts = connection_options_for(client.req.uri)

        EventMachine.bind_connect(@connopts.bind, @connopts.bind_port,
                                  @connopts.host, @connopts.port,
                                  HttpStubConnection) do |conn|
          @stubbed_connection = false
          @deferred = false
          @conn = conn

          conn.parent = self
          conn.pending_connect_timeout = @connopts.connect_timeout
          conn.comm_inactivity_timeout = @connopts.inactivity_timeout
        end
        @conn.callback { client.connection_completed }
      rescue EventMachine::ConnectionError => e
        @clients.pop.close(e.message)
      end

      # The host, port and TLS settings of the options come from the URI, and
      # not every em-http-request version has setters for them.
      def connection_options_for(uri)
        options = {
          connect_timeout: @connopts.connect_timeout,
          inactivity_timeout: @connopts.inactivity_timeout,
          tls: @connopts.tls.dup,
          proxy: @connopts.proxy
        }
        options[:bind] = {host: @connopts.bind, port: @connopts.bind_port} if @connopts.bind

        HttpConnectionOptions.new(uri.dup, options)
      end

      def reconnect_for_redirect(client)
        @conn.set_deferred_status :unknown

        if @connopts.proxy
          @conn.reconnect(@connopts.host, @connopts.port)
        else
          @conn.reconnect(client.req.host, client.req.port)
        end

        @conn.pending_connect_timeout = @connopts.connect_timeout
        @conn.comm_inactivity_timeout = @connopts.inactivity_timeout
        @conn.callback { client.connection_completed }
      rescue EventMachine::ConnectionError => e
        @clients.pop.close(e.message)
      end
    end

    class WebMockHttpClient < EventMachine::HttpClient
      include HttpEncoding
      # A YAML or Marshal dump names the cookie jar EventMachine::HttpClient::CookieJar,
      # which is this class while WebMock is enabled, and loading a dump looks
      # the constant up without the superclass.
      CookieJar = superclass.const_get(:CookieJar, false) if superclass.const_defined?(:CookieJar, false)

      def uri
        @req.uri
      end

      def setup(response, uri, error = nil)
        @last_effective_url = @uri = uri
        if error
          on_error(error)
          @conn.drop_client
          fail(self)
        else
          conn = @conn
          followed = @req.followed
          conn.receive_data(response)
          if @deferred_status == :failed
            conn.clear_pending_redirects if conn.stubbed_connection?
          elsif @req.followed > followed
            conn.unbind if conn.stubbed_connection? && conn.pending_redirects?
          elsif @deferred_status != :succeeded
            succeed(self)
          end
        end
      end

      # em-http-request exposes response headers with hyphens folded into
      # underscores. Keep the parser's names for recording, including on
      # older versions that don't expose HttpResponseHeader#raw.
      def parse_response_header(headers, version, status)
        @webmock_response_headers = headers
        super
      end

      def connection_completed
        @state = :response_header
        send_request(*headers_and_body_processed_by_middleware)
      end

      def send_request(head, body)
        if (response = stubbed_webmock_response)
          WebMock::CallbackRegistry.invoke_callbacks({lib: :em_http_request}, request_signature, response)
          @uri ||= nil
          EM.next_tick {
            setup(make_raw_response(response), @uri,
                  response.should_timeout ? Errno::ETIMEDOUT : nil)
          }
          self
        elsif WebMock.net_connect_allowed_for_request?(request_signature)
          super
        else
          raise WebMock::NetConnectNotAllowedError.new(request_signature)
        end
      end

      def unbind(reason = nil)
        if !stubbed_webmock_response && WebMock::CallbackRegistry.any_callbacks?
          webmock_response = build_webmock_response
          WebMock::CallbackRegistry.invoke_callbacks(
            {lib: :em_http_request, real_request: true},
            request_signature,
            webmock_response)
        end
        @request_signature = nil
        @headers_and_body_processed_by_middleware = nil
        @webmock_response_headers = nil
        remove_instance_variable(:@stubbed_webmock_response) if defined?(@stubbed_webmock_response)

        super
      end

      def request_signature
        @request_signature ||= build_request_signature
      end

      def stubbed_webmock_response
        unless defined?(@stubbed_webmock_response)
          signature = request_signature
          recorded = if signature.body.respond_to?(:read) && signature.body.respond_to?(:eof?)
            signature.with_body_values { |stream| WebMock::Util::UploadBody.read(stream, signature.headers) }
          else
            signature
          end
          @stubbed_webmock_response = WebMock::StubRegistry.instance.response_for_request(signature, record: recorded)
        end

        @stubbed_webmock_response
      end

      def get_response_cookie(name)
        name = name.to_s

        raw_cookie = response_header.cookie
        raw_cookie = [raw_cookie] if raw_cookie.is_a? String

        cookie = raw_cookie.detect { |c| c.start_with? name }
        cookie and cookie.split('=', 2)[1]
      end

      private

      def build_webmock_response
        webmock_response = WebMock::Response.new
        webmock_response.status = [response_header.status, response_header.http_reason]
        webmock_response.headers = @webmock_response_headers || {}
        webmock_response.body = response
        webmock_response
      end

      def headers_and_body_processed_by_middleware
        @headers_and_body_processed_by_middleware ||= begin
          head, body = build_request, @req.body
          @conn.middleware.each do |m|
            head, body = m.request(self, head, body) if m.respond_to?(:request)
          end
          [head, body]
        end
      end

      def build_request_signature
        headers, body = headers_and_body_processed_by_middleware

        method = @req.method
        uri = @req.uri.clone
        query = @req.query

        uri.query = encode_query(@req.uri, query).slice(/\?(.*)/, 1)
        uri.fragment = nil
        uri.scheme = uri.scheme.downcase if uri.scheme

        body = form_encode_body(body) if body.is_a?(Hash)

        if headers['authorization'] && headers['authorization'].is_a?(Array)
          headers['Authorization'] = WebMock::Util::Headers.basic_auth_header(headers.delete('authorization'))
        end

        WebMock::RequestSignature.new(
          method.downcase.to_sym,
          uri.to_s,
          proxy_unsupported_by: "em-http-request",
          body: body || (@req.file && File.read(@req.file)),
          headers: headers
        )
      end

      def make_raw_response(response)
        response.raise_error_if_any

        status, headers, body = response.status, response.headers, response.body
        headers ||= {}

        response_string = []
        response_string << "HTTP/1.1 #{status[0]} #{status[1]}"

        headers["Content-Length"] = body.bytesize unless headers["Content-Length"]
        headers.each do |header, value|
          if header =~ /set-cookie/i
            [value].flatten.each do |cookie|
              response_string << "#{header}: #{cookie}"
            end
          else
            value = value.join(", ") if value.is_a?(Array)

            # WebMock's internal processing will not handle the body
            # correctly if the header indicates that it is chunked, unless
            # we also create all the chunks.
            # It's far easier just to remove the header.
            next if header =~ /transfer-encoding/i && value =~/chunked/i

            response_string << "#{header}: #{value}"
          end
        end if headers

        response_string << "" << body
        response_string.join("\n")
      end
    end
  end
end
