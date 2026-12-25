# frozen_string_literal: true

begin
  require 'httpclient'
  require 'jsonclient' # defined in 'httpclient' gem as well
rescue LoadError
  # httpclient not found
  # or jsonclient not defined (in old versions of httclient gem)
end

if defined?(::HTTPClient)
  require 'delegate'

  module WebMock
    module HttpLibAdapters
      class HTTPClientAdapter < HttpLibAdapter
        adapter_for :httpclient

        unless const_defined?(:OriginalHttpClient)
          OriginalHttpClient = ::HTTPClient
        end

        unless const_defined?(:OriginalJsonClient)
          OriginalJsonClient = ::JSONClient if defined?(::JSONClient)
        end

        def self.enable!
          Object.send(:remove_const, :HTTPClient)
          Object.send(:const_set, :HTTPClient, WebMockHTTPClient)
          if defined? ::JSONClient
            Object.send(:remove_const, :JSONClient)
            Object.send(:const_set, :JSONClient, WebMockJSONClient)
          end
        end

        def self.disable!
          Object.send(:remove_const, :HTTPClient)
          Object.send(:const_set, :HTTPClient, OriginalHttpClient)
          if defined? ::JSONClient
            Object.send(:remove_const, :JSONClient)
            Object.send(:const_set, :JSONClient, OriginalJsonClient)
          end
        end
      end
    end
  end

  module WebMockHTTPClients
    # HTTPClient publishes headers before it writes the body to the caller's
    # pipe. Capture the chunks upstream so callbacks never read from that pipe.
    class RecordingSession < SimpleDelegator
      def initialize(session, body)
        super(session)
        @body = body
      end

      def get_body
        __getobj__.get_body do |chunk|
          @body << chunk.b
          yield chunk
        end
      end
    end

    class RecordingSessionManager < Struct.new(:manager, :body)
      def query(req, proxy)
        RecordingSession.new(manager.query(req, proxy), body)
      end

      def keep(session)
        manager.keep(session.__getobj__)
      end
    end

    class RecordingConnection
      attr_reader :response, :body

      def initialize(connection)
        @connection = connection
        @body = ''.b
      end

      def push(response)
        @response = response
        # HTTPClient's loopback responses bypass the session entirely.
        @body.replace(response.content.string) if response.content.is_a?(StringIO)
        @connection.push(response)
      end
    end

    class ResponseFilter < Struct.new(:filter)
      def filter_request(_req)
      end

      def filter_response(req, response)
        filter.filter_response(req, response)
      end
    end
    private_constant :RecordingConnection, :RecordingSessionManager, :RecordingSession, :ResponseFilter

    def do_get_block(req, proxy, conn, &block)
      filters = apply_request_filters(req, proxy)
      request_signature = build_request_signature(req)
      WebMock::RequestRegistry.instance.put(request_signature)
      webmock_response = WebMock::StubRegistry.instance.response_for_request(request_signature)
      if webmock_response
        response = build_httpclient_response(webmock_response, false, req.header, &block)
        filters.each { |filter| filter.filter_response(req, response) }
        conn.push(response)
        WebMock::CallbackRegistry.invoke_callbacks(
          {lib: :httpclient}, request_signature, webmock_response)
        # Return the response, as HTTPClient#do_get_block does. Libraries that
        # wrap the method to trace requests read its result.
        response
      elsif WebMock.net_connect_allowed_for_request?(request_signature)
        clone(freeze: false).send_prepared_sync_request(req, proxy, conn, filters, request_signature, &block)
      else
        raise WebMock::NetConnectNotAllowedError.new(request_signature)
      end
    end

    def do_request_async(method, uri, query, body, extheader)
      req = create_request(method, uri, query, body, extheader)
      proxy = no_proxy?(uri) ? nil : @proxy
      filters = apply_request_filters(req, proxy)
      request_signature = build_request_signature(req)
      WebMock::RequestRegistry.instance.put(request_signature)

      webmock_response = WebMock::StubRegistry.instance.response_for_request(request_signature)
      unless webmock_response || WebMock.net_connect_allowed_for_request?(request_signature)
        raise WebMock::NetConnectNotAllowedError.new(request_signature)
      end

      # Keep the prepared request, including any headers its filters assigned.
      # HTTPClient's do_request_async would create a second request in the worker.
      conn = ::HTTPClient::Connection.new
      conn.async_thread = Thread.new do
        begin
          if webmock_response
            response = build_httpclient_response(webmock_response, true, req.header)
            filters.each { |filter| filter.filter_response(req, response) }
            conn.push(response)
            WebMock::CallbackRegistry.invoke_callbacks({lib: :httpclient}, request_signature, webmock_response)
          else
            clone(freeze: false).send_prepared_async_request(req, proxy, conn, filters, request_signature)
          end
        rescue Exception => e
          conn.push e
        end
      end
      conn
    end

    def build_httpclient_response(webmock_response, stream = false, req_header = nil, &block)
      body = stream ? StringIO.new(webmock_response.body) : webmock_response.body
      response = HTTP::Message.new_response(body, req_header)
      response.header.init_response(webmock_response.status[0])
      response.reason=webmock_response.status[1]
      webmock_response.headers.to_a.each { |name, value| response.header.set(name, value) }

      raise HTTPClient::TimeoutError if webmock_response.should_timeout
      webmock_response.raise_error_if_any

      block.call(response, body) if block && body && body.bytesize > 0

      response
    end

    def build_webmock_response(httpclient_response, body = nil)
      webmock_response = WebMock::Response.new
      webmock_response.status = [httpclient_response.status, httpclient_response.reason]

      webmock_response.headers = {}.tap do |hash|
        httpclient_response.header.all.each do |(key, value)|
          if hash.has_key?(key)
            hash[key] = Array(hash[key]) + [value]
          else
            hash[key] = value
          end
        end
      end

      if body
        webmock_response.body = body
      elsif httpclient_response.content.respond_to?(:read)
        webmock_response.body = httpclient_response.content.read
        body = HTTP::Message::Body.new
        body.init_response(StringIO.new(webmock_response.body))
        httpclient_response.body = body
      else
        webmock_response.body = httpclient_response.content
      end
      webmock_response
    end

    def build_request_signature(req)
      uri = WebMock::Util::URI.heuristic_parse(req.header.request_uri.to_s)
      if req.header.request_query
        # HTTPClient sends the query argument after the query in the URI
        query = encoded_request_query(req.header.request_query)
        uri.query = [uri.query, query].reject { |part| part.to_s.empty? }.join('&')
      end
      uri.port = req.header.request_uri.port

      headers = req.header.all.inject({}) do |hdrs, header|
        hdrs[header[0]] ||= []
        hdrs[header[0]] << header[1]
        hdrs
      end
      headers = headers_from_session(uri).merge(headers)

      WebMock::RequestSignature.new(
        req.header.request_method.downcase.to_sym,
        uri.to_s,
        proxy_unsupported_by: "HTTPClient",
        body: req.http_body.dump,
        headers: headers
      )
    end

    # HTTPClient reads IO-valued parameters while escaping them. Inspect a
    # snapshot so a real request can still read its query from the same IO.
    def encoded_request_query(query)
      readers = {}.compare_by_identity
      unless ::HTTP::Message.multiparam_query?(query)
        return ::HTTP::Message.create_query_part_str(query_reader(query, readers))
      end

      pairs = query.map do |key, value|
        items = Array.try_convert(value)
        value = if items
          items.map { |item| query_reader(item, readers) }
        else
          query_reader(value, readers)
        end
        [key, value]
      end
      # In HTTPClient's encoded pairs a plus always represents a space,
      # including in names. A literal plus is already escaped as %2B.
      ::HTTP::Message.create_query_part_str(pairs).gsub("+", "%20")
    end

    def query_reader(value, readers)
      return value unless value.respond_to?(:read)
      readers[value] ||= StringIO.new(WebMock::Util::UploadBody.read(value, {}))
    end
    private :encoded_request_query, :query_reader

    protected

    # Only the per-request copy changes its filter list. It shares the client's
    # sessions and lets HTTPClient run the response filters at the normal time.
    def send_prepared_sync_request(req, proxy, conn, filters, request_signature, &block)
      @request_filter = filters.map { |filter| ResponseFilter.new(filter) }
      if block
        body = ''
        do_get_block_without_webmock(req, proxy, conn) do |http_res, chunk|
          if chunk && chunk.bytesize > 0
            body += chunk
            block.call(http_res, chunk)
          end
        end
      else
        do_get_block_without_webmock(req, proxy, conn)
      end
      res = conn.pop
      conn.push(res)
      if WebMock::CallbackRegistry.any_callbacks?
        webmock_response = build_webmock_response(res, body)
        WebMock::CallbackRegistry.invoke_callbacks(
          {lib: :httpclient, real_request: true}, request_signature,
          webmock_response)
      end
      res
    end

    def send_prepared_async_request(req, proxy, conn, filters, request_signature)
      @request_filter = filters.map { |filter| ResponseFilter.new(filter) }
      if WebMock::CallbackRegistry.any_callbacks?
        recorder = RecordingConnection.new(conn)
        @session_manager = RecordingSessionManager.new(@session_manager, recorder.body)
      end

      protect_keep_alive_disconnected { do_get_stream(req, proxy, recorder || conn) }
      if recorder
        response = build_webmock_response(recorder.response, recorder.body)
        WebMock::CallbackRegistry.invoke_callbacks({lib: :httpclient, real_request: true}, request_signature, response)
      end
    end

    private

    def apply_request_filters(req, proxy)
      # Recent HTTPClient versions select the applicable proxy filters here.
      return filter_request(req, proxy) if respond_to?(:filter_request, true)

      @request_filter.each { |filter| filter.filter_request(req) }
    end

    # some of the headers sent by HTTPClient are derived from
    # the client session
    def headers_from_session(uri)
      session_headers = HTTP::Message::Headers.new
      @session_manager.send(:open, uri).send(:set_header, MessageMock.new(session_headers))
      session_headers.all.inject({}) do |hdrs, header|
        hdrs[header[0]] = header[1]
        hdrs
      end
    end
  end

  class WebMockHTTPClient < HTTPClient
    alias_method :do_get_block_without_webmock, :do_get_block

    include WebMockHTTPClients
  end

  if defined? ::JSONClient
    class WebMockJSONClient < JSONClient
      alias_method :do_get_block_without_webmock, :do_get_block

      include WebMockHTTPClients
    end
  end


  # Mocks a HTTPClient HTTP::Message
  class MessageMock
    attr_reader :header

    def initialize(headers)
      @header = headers
    end

    def http_version=(value);end
  end

end
