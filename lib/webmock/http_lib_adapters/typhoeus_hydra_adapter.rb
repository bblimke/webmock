# frozen_string_literal: true

begin
  require 'typhoeus'
  require 'pathname'
rescue LoadError
  # typhoeus not found
end

if defined?(Typhoeus)
  WebMock::VersionChecker.new('Typhoeus', Typhoeus::VERSION, '0.3.2').check_version!

  module WebMock
    module HttpLibAdapters
      class TyphoeusAdapter < HttpLibAdapter
        adapter_for :typhoeus

        def self.enable!
          @disabled = false
          add_before_callback
          add_after_request_callback
          ::Typhoeus::Config.block_connection = true
        end

        def self.disable!
          @disabled = true
          remove_after_request_callback
          remove_before_callback
          ::Typhoeus::Config.block_connection = false
        end

        def self.disabled?
          !!@disabled
        end

        def self.add_before_callback
          unless Typhoeus.before.include?(BEFORE_CALLBACK)
            Typhoeus.before << BEFORE_CALLBACK
          end
        end

        def self.remove_before_callback
          Typhoeus.before.delete_if {|v| v == BEFORE_CALLBACK }
        end

        def self.add_after_request_callback
          unless Typhoeus.on_complete.include?(AFTER_REQUEST_CALLBACK)
            Typhoeus.on_complete << AFTER_REQUEST_CALLBACK
          end
        end

        def self.remove_after_request_callback
          Typhoeus.on_complete.delete_if {|v| v == AFTER_REQUEST_CALLBACK }
        end

        def self.build_request_signature(req, url = req.url)
          uri = WebMock::Util::URI.heuristic_parse(url)
          uri.path = uri.normalized_path.gsub("[^:]//","/")

          headers = req.options[:headers]&.transform_keys(&:to_s)

          if req.options[:userpwd]
            headers['Authorization'] = WebMock::Util::Headers.basic_auth_header(req.options[:userpwd])
          end

          # libcurl sends the cookie option as a Cookie header, unless the
          # request already has one. With libcurl's cookie engine on, it adds
          # the cookies it keeps to that header, which can't be known here.
          cookie = req.options[:cookie]
          cookie_engine = %i[cookiefile cookiejar cookielist].any? { |option| req.options[option] }
          if cookie && !cookie_engine && (headers || {}).keys.none? { |name| name.to_s.casecmp?('Cookie') }
            headers = (headers || {}).merge('Cookie' => cookie)
          end

          body = req.options[:body]
          form = body.is_a?(Hash)
          body = WebMock::Util::QueryMapper.values_to_query(body) if form

          request_signature = WebMock::RequestSignature.new(
            req.options[:method] || :get,
            uri.to_s,
            body: body,
            headers: headers,
            proxy: WebMock::Util::Proxy.curl(req.options[:proxy], req.options[:proxyport],
              req.options[:proxytype], req.options[:proxyuserpwd])
          )

          add_form_content_type(request_signature, req) if form
          req.instance_variable_set(:@__webmock_request_signature, request_signature)

          request_signature
        end

        # libcurl adds this header when Ethon sends a Hash body as a URL
        # encoded form: for a POST, even with an empty form, and for other
        # methods with a form that isn't empty, except PUT, which Ethon
        # uploads, and HEAD, which sends no body. A multipart form, with a
        # file or the multipart option, is sent with a boundary instead, which
        # isn't recorded. Ethon's own form decides whether a form is empty or
        # multipart, since that differs between Ethon versions. With the
        # nobody option, or when Ethon can't read the form, such as for a
        # file without a path, no header is recorded, as before.
        def self.add_form_content_type(signature, req)
          headers = signature.headers || {}
          return if headers.key?('Content-Type') || req.options[:nobody] || !defined?(::Ethon::Easy::Form)

          form = ::Ethon::Easy::Form.new(nil, req.options[:body], req.options[:multipart])
          if form.empty?
            return unless signature.method == :post
          else
            return if [:put, :head].include?(signature.method)
            form.params_encoding = req.options.fetch(:params_encoding, :typhoeus)
            return if form.multipart?
          end

          signature.headers = headers.merge('Content-Type' => 'application/x-www-form-urlencoded')
        rescue StandardError
          nil
        end

        def self.signature_for_history(signature)
          return signature unless signature.body.is_a?(Array)

          # Ethon uploads file parts by path and stringifies non-scalar form values.
          signature.with_body_values do |value|
            case value
            when File, Tempfile then Pathname.new(value.path)
            when String, Numeric, Symbol, TrueClass, FalseClass, NilClass then value
            else value.to_s
            end
          end
        end

        def self.build_webmock_response(typhoeus_response)
          webmock_response = WebMock::Response.new
          webmock_response.status = [typhoeus_response.code, typhoeus_response.status_message]
          webmock_response.body = typhoeus_response.body
          webmock_response.headers = typhoeus_response.headers
          webmock_response
        end

        def self.generate_typhoeus_response(webmock_response, url, omit_body: false)
          response_options = if webmock_response.should_timeout
            {
              code: 0,
              status_message: "",
              body: "",
              headers: {},
              return_code: :operation_timedout,
              response_headers: ""
            }
          else
            {
              code: webmock_response.status[0],
              status_message: webmock_response.status[1],
              body: omit_body ? ''.b : webmock_response.body,
              headers: webmock_response.headers,
              return_code: :ok,
              response_headers: response_headers_string(webmock_response)
            }
          end
          response = ::Typhoeus::Response.new(response_options.merge(
            effective_url: effective_url(url),
            total_time: 0.0,
            starttransfer_time: 0.0,
            appconnect_time: 0.0,
            pretransfer_time: 0.0,
            connect_time: 0.0,
            namelookup_time: 0.0,
            redirect_time: 0.0
          ))
          response.mock = :webmock
          response
        end

        def self.finish_stubbed_request(request, webmock_response, url)
          chunks = webmock_response.body_chunks
          if chunks && (request.options[:nobody] || !webmock_response.body_chunks_permitted?(request.options[:method]) ||
                        webmock_response.should_timeout || webmock_response.exception)
            chunks = []
          end
          omit_body = chunks && (chunks.empty? || (request.respond_to?(:streaming?) && request.streaming?))
          response = generate_typhoeus_response(webmock_response, url, omit_body: omit_body)
          request.execute_headers_callbacks(response) if request.respond_to?(:on_headers)
          if request.respond_to?(:streaming?) && request.streaming?
            response.options[:response_body] = "".dup
            if chunks
              stream_body_chunks(request, response, chunks)
            else
              request.on_body.each { |callback| callback.call(webmock_response.body, response) }
            end
          end
          request.finish(response)
          webmock_response.raise_error_if_any
        end

        # Typhoeus ignores transport errors on mocked responses. Ask it how
        # an unmocked response with the same curl result would report its status.
        module AbortedTransfer
          %i[success? failure? modified?].each do |predicate|
            define_method(predicate) { ::Typhoeus::Response.new(options).public_send(predicate) }
          end
        end

        def self.stream_body_chunks(request, response, chunks)
          chunks.each do |chunk|
            data = chunk.dup
            if request.on_body.any? { |callback| :abort == callback.call(data, response) }
              response.options[:return_code] = :write_error
              response.extend(AbortedTransfer)
              break
            end
          end
        end

        # Without response_headers, Typhoeus builds them for a mocked response
        # from its return_code, as in "HTTP/1.1 ok Mock Reason Phrase".
        def self.response_headers_string(webmock_response)
          code, reason = webmock_response.status
          lines = ["HTTP/1.1 #{code} #{reason}"]
          (webmock_response.headers || {}).each do |name, values|
            Array(values).each { |value| lines << "#{name}: #{value}" }
          end
          # Bytes, as in a real response, so values in different encodings join.
          lines.map(&:b).join("\r\n") + "\r\n\r\n"
        end

        # The request URL as curl reports it: with its port, query and encoding as
        # given, but with a lower case scheme, http:// when there is none, dot
        # segments resolved, "/" for an empty path and no empty query or
        # fragment. Like curl's, it is a binary string.
        def self.effective_url(url)
          # A scheme needs at least one slash after it, so localhost:3000 has
          # none. heuristic_parse turns http:/ and http:/// into http://.
          url = "http://#{url}" unless url.match?(%r{\A[a-z][a-z0-9+.\-]*:/}i)
          uri = WebMock::Util::URI.heuristic_parse(url)
          uri.scheme = uri.scheme.downcase
          uri.path = Addressable::URI.normalize_path(uri.path)
          uri.path = "/" if uri.path.empty?
          uri.query = nil if uri.query == ""
          uri.fragment = nil if uri.fragment == ""
          uri.to_s.b
        end

        def self.request_hash(request_signature)
          hash = {}

          hash[:body]    = request_signature.body
          hash[:headers] = request_signature.headers

          hash
        end

        AFTER_REQUEST_CALLBACK = Proc.new do |response|
          request = response.request
          # Another before callback, such as VCR's Typhoeus hook, can answer a
          # request before WebMock's runs, and then WebMock has nothing to
          # report. The signature is taken once, so a request that runs again
          # isn't reported with the one from its earlier run.
          next unless request.instance_variable_defined?(:@__webmock_request_signature)
          request_signature = request.remove_instance_variable(:@__webmock_request_signature)
          webmock_response =
            ::WebMock::HttpLibAdapters::TyphoeusAdapter.
              build_webmock_response(response)
          if response.mock
            WebMock::CallbackRegistry.invoke_callbacks(
              {lib: :typhoeus},
              request_signature,
              webmock_response
            )
          else
            WebMock::CallbackRegistry.invoke_callbacks(
              {lib: :typhoeus, real_request: true},
              request_signature,
              webmock_response
            )
          end
        end

        BEFORE_CALLBACK = Proc.new do |request|
          Typhoeus::Expectation.all.delete_if {|e| e.from == :webmock }
          res = true

          unless WebMock::HttpLibAdapters::TyphoeusAdapter.disabled?
            # Typhoeus builds a curl handle to work out the URL, so do it once.
            url = request.url
            request_signature = ::WebMock::HttpLibAdapters::TyphoeusAdapter.build_request_signature(request, url)
            request.block_connection = false;

            recorded = ::WebMock::HttpLibAdapters::TyphoeusAdapter.signature_for_history(request_signature)

            if webmock_response = ::WebMock::StubRegistry.instance.response_for_request(request_signature, record: recorded)
              ::WebMock::HttpLibAdapters::TyphoeusAdapter.finish_stubbed_request(request, webmock_response, url)
              res = false
            elsif !WebMock.net_connect_allowed_for_request?(request_signature)
              # The request doesn't complete, so the callback that takes the
              # signature off it doesn't run.
              request.remove_instance_variable(:@__webmock_request_signature)
              raise WebMock::NetConnectNotAllowedError.new(request_signature)
            end
          end
          res
        end
      end
    end
  end
end
