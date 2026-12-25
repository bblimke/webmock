# frozen_string_literal: true

begin
  require 'excon'
rescue LoadError
  # excon not found
end

if defined?(Excon)
  WebMock::VersionChecker.new('Excon', Excon::VERSION, '0.27.5').check_version!

  module WebMock
    module HttpLibAdapters

      class ExconAdapter < HttpLibAdapter
        PARAMS_TO_DELETE = [:expects, :idempotent,
                            :instrumentor_name, :instrumentor,
                            :response_block,
                            :__construction_args, :__webmock_explicit_proxy, :stack,
                            :connection, :response]

        adapter_for :excon

        instance_exec do
          @original_excon_mock_default = nil
          @stub = nil
        end

        def self.enable!
          self.add_excon_stub
        end

        def self.disable!
          self.remove_excon_stub
        end

        def self.add_excon_stub
          if not @stub
            @original_excon_mock_default = ::Excon.defaults[:mock]
            ::Excon.defaults[:mock] = true
            @stub = ::Excon.stub({}) do |params|
              self.handle_request(params)
            end
          end
        end

        def self.remove_excon_stub
          ::Excon.defaults[:mock] = @original_excon_mock_default
          @original_excon_mock_default = nil
          Excon.stubs.delete(@stub)
          @stub = nil
        end

        def self.handle_request(params)
          mock_request  = self.build_request params.dup
          WebMock::RequestRegistry.instance.put(mock_request)

          if mock_response = WebMock::StubRegistry.instance.response_for_request(mock_request)
            self.perform_callbacks(mock_request, mock_response, real_request: false)
            self.real_response(mock_response, params)
          elsif WebMock.net_connect_allowed_for_request?(mock_request)
            conn = new_excon_connection(params)
            real_response = conn.request(request_params_from(params.merge(mock: false)))

            ExconAdapter.perform_callbacks(mock_request, ExconAdapter.mock_response(real_response), real_request: true)

            real_response.data
          else
            raise WebMock::NetConnectNotAllowedError.new(mock_request)
          end
        end

        def self.new_excon_connection(params)
          # Ensure the connection is constructed with the exact same args
          # that the orginal connection was constructed with.
          args = params.fetch(:__construction_args)
          ::Excon::Connection.new(connection_params_from args.merge(mock: false))
        end

        def self.connection_params_from(hash)
          hash = hash.dup
          PARAMS_TO_DELETE.each { |key| hash.delete(key) }
          hash
        end

        def self.request_params_from(hash)
          hash = hash.dup
          if defined?(Excon::VALID_REQUEST_KEYS)
            hash.reject! {|key,_| !Excon::VALID_REQUEST_KEYS.include?(key) }
          end
          PARAMS_TO_DELETE.each { |key| hash.delete(key) }
          hash
        end

        def self.to_query(hash)
          string = "".dup
          for key, values in hash
            if values.nil?
              string << key.to_s << '&'
            else
              for value in [*values]
                string << key.to_s << '=' << CGI.escape(value.to_s) << '&'
              end
            end
          end
          string.chop! # remove trailing '&'
        end

        def self.build_request(params)
          params = params.dup
          params.delete(:user)
          params.delete(:password)
          method  = (params.delete(:method) || :get).to_s.downcase.to_sym
          params[:query] = to_query(params[:query]) if params[:query].is_a?(Hash)
          uri = Addressable::URI.new(params).to_s
          WebMock::RequestSignature.new method, uri, body: body_from(params), headers: params[:headers]&.transform_keys(&:to_s),
            proxy: explicit_proxy(params)
        end

        def self.explicit_proxy(params)
          proxy = params[:__webmock_explicit_proxy]
          # Excon chooses a Unix socket first, then SOCKS, then the HTTP proxy.
          return proxy if !params[:socks5_proxy] || params[:scheme] == "unix" || proxy&.dig("scheme") == "unix"

          address = params[:socks5_proxy].to_s.delete_prefix("socks5://")
          if address.include?("@")
            # Excon treats SOCKS credentials as literal text, including percent signs.
            credentials, address = address.split("@", 2)
            username, password = credentials.split(":", 2)
          end
          socks = WebMock::Util::Proxy.parse(address, default_scheme: "socks5") { 1080 }
          return {} unless socks && socks["host"]
          socks["username"] = username if username
          socks["password"] = password if password
          socks
        rescue EncodingError, ArgumentError
          {}
        end

        def self.body_from(params)
          body = params[:body]
          return body unless body.respond_to?(:read)

          contents = body.read
          body.rewind if body.respond_to?(:rewind)
          contents
        end

        def self.real_response(mock, params)
          raise Excon::Errors::Timeout if mock.should_timeout
          mock.raise_error_if_any
          headers = mock.headers || {}
          # Copies, so changes to a response's cookies can't reach the stub.
          cookies = Array(headers["Set-Cookie"]).map(&:dup)
          # Excon joins repeated headers, and lists each cookie in :cookies.
          headers = headers.merge("Set-Cookie" => join_cookies(cookies)) if cookies.size > 1
          response = {
            status: mock.status[0].to_i,
            reason_phrase: mock.status[1],
            headers: headers,
            cookies: cookies
          }
          chunks = mock.body_chunks
          if chunks && (params[:method].to_s.downcase == 'connect' || !mock.body_chunks_permitted?(params[:method]))
            response[:body] = ''.b
          elsif chunks && params[:response_block] && !unexpected_status?(params, response[:status])
            response[:body] = ''.b
            response[:webmock_body_chunks] = chunks
          else
            response[:body] = mock.body
          end
          response
        end

        def self.unexpected_status?(params, status)
          params.key?(:expects) && params[:middlewares].include?(::Excon::Middleware::Expects) &&
            !Array(params[:expects]).include?(status)
        end

        # Deliver during Excon's response phase, including for pipelined requests.
        module ChunkedResponse
          def response_call(datum)
            if datum[:response] && (chunks = datum[:response].delete(:webmock_body_chunks))
              headers = datum[:response][:headers]
              chunked = Array(headers['Transfer-Encoding']).join(',').split(',').last.to_s.strip.casecmp?('chunked')
              total = headers['Content-Length'].to_i if !chunked && headers['Content-Length']
              remaining = total
              each_body_chunk(chunks, chunked ? nil : datum[:chunk_size]) do |part|
                remaining = [remaining - part.bytesize, 0].max if total
                datum[:response_block].call(part, remaining, total)
              end
            end
            super
          end

          private

          def each_body_chunk(chunks, limit)
            chunks.each do |chunk|
              if limit && limit > 0 && chunk.bytesize > limit
                (0...chunk.bytesize).step(limit) { |offset| yield chunk.byteslice(offset, limit) }
              else
                yield chunk.dup
              end
            end
          end
        end

        # Joined as Excon joins them, or as bytes when they are in
        # incompatible encodings, as a server sends them.
        def self.join_cookies(cookies)
          cookies.join(", ")
        rescue Encoding::CompatibilityError
          cookies.map(&:b).join(", ".b)
        end

        def self.mock_response(real)
          mock = WebMock::Response.new
          mock.status  = [real.status, real.reason_phrase]
          mock.headers = real.headers
          # Excon joins the cookies of a response in its header, so callbacks,
          # such as VCR's, get each one from the list Excon keeps.
          # Copies, so a callback that changes one doesn't change the response.
          cookies = real.data[:cookies]
          if cookies && cookies.size > 1
            mock.headers = real.headers.to_h.reject { |name, _| name.casecmp?("Set-Cookie") }.merge("Set-Cookie" => cookies.map(&:dup))
          end
          mock.body    = real.body.dup
          mock
        end

        def self.perform_callbacks(request, response, options = {})
          return unless WebMock::CallbackRegistry.any_callbacks?
          WebMock::CallbackRegistry.invoke_callbacks(options.merge(lib: :excon), request, response)
        end
      end
    end
  end

  Excon::Middleware::Mock.prepend(WebMock::HttpLibAdapters::ExconAdapter::ChunkedResponse)

  Excon::Connection.class_eval do
    def self.new(args = {})
      args = args.dup
      args.delete(:__construction_args)
      args = args.merge(proxy: Excon.defaults[:proxy]) if !args.key?(:proxy) && Excon.defaults[:proxy]
      # RedirectFollower passes the previous connection data, including any
      # proxy Excon resolved from ENV. Keep the original explicit setting.
      explicit_proxy = args.delete(:__webmock_explicit_proxy) do
        WebMock::Util::Proxy.parse(args[:proxy]) { |scheme| ::URI.scheme_list[scheme.upcase]&.default_port }
      end
      super(args).tap do |instance|
        instance.data[:__construction_args] = args
        instance.data[:__webmock_explicit_proxy] = explicit_proxy
      end
    end
  end

  # Suppresses Excon connection argument validation warning
  Excon::VALID_CONNECTION_KEYS.concat([:__construction_args, :__webmock_explicit_proxy])
end
