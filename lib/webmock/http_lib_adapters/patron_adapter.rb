# frozen_string_literal: true

require 'stringio'

begin
  require 'patron'
rescue LoadError
  # patron not found
end

if defined?(::Patron::Session)
  module WebMock
    module HttpLibAdapters
      class PatronAdapter < ::WebMock::HttpLibAdapter
        adapter_for :patron

        OriginalPatronSession = ::Patron::Session unless const_defined?(:OriginalPatronSession)

        # Patron 1.0 moved Response.new to keyword arguments, see https://github.com/toland/patron/issues/209
        PATRON_RESPONSE_TAKES_KEYWORDS =
          ::Patron::Response.instance_method(:initialize).parameters.include?([:keyreq, :url])

        # Patron 1.2 sets CURLOPT_POSTREDIR for non-POST requests and uses
        # CURLFOLLOW_OBEYCODE when its libcurl headers provide it.
        KEEPS_NON_POST_BODY_ON_301_302 = Gem::Version.new(::Patron::VERSION) >= Gem::Version.new("1.2")
        USES_CURLFOLLOW_OBEYCODE = KEEPS_NON_POST_BODY_ON_301_302 &&
          (::Patron.libcurl_version_exact <=> [8, 13, 0]) >= 0

        # Patron 1.1 added streaming uploads and Session#stream together.
        STREAMS_IO_UPLOADS = OriginalPatronSession.public_method_defined?(:stream)

        class WebMockPatronSession < ::Patron::Session
          def handle_request(req)
            req, request_signature, webmock_response, redirects = PatronAdapter.follow_redirects(req)

            if webmock_response
              PatronAdapter.handle_file_name(req, webmock_response)
              res = PatronAdapter.build_patron_response(webmock_response, default_response_charset, req.url, redirects)
              PatronAdapter.invoke_callbacks(request_signature, webmock_response)
              res
            else
              res = if !STREAMS_IO_UPLOADS && req.action == :get && req.file_name && redirects > 0 && req.max_redirects == 0
                download_at_redirect_limit(req, req.file_name, redirects) { |download| super(download) }
              else
                super(req)
              end
              PatronAdapter.handle_real_response(req, request_signature, res, redirects)
              res
            end
          end

          # Patron 1.1 sends #get_file and streamed requests past
          # #handle_request
          if ::Patron::Session.public_method_defined?(:stream)
            def stream(action, url, headers = {}, **options, &block)
              return super unless block

              req = build_request(action, url, headers, **options)
              req, request_signature, webmock_response, redirects, recorded_body = PatronAdapter.follow_redirects(req)

              if webmock_response
                PatronAdapter.stream_stubbed_response(webmock_response, request_signature,
                  default_response_charset, recorded_body.to_s.bytesize, req.url, redirects, &block)
              else
                # Callbacks run once the head has arrived, so they also run
                # when the block leaves before the end of the body
                # Use the resolved request, without rebuilding it from the
                # session defaults and the original URL.
                run_stream(req) do |stream|
                  PatronAdapter.handle_real_response(req, request_signature, stream, redirects)
                  yield stream
                end.__send__(:receipt)
              end
            end

            private

            # Called by #get_file, and by #request for a GET with a file
            def download(req, path)
              req, request_signature, webmock_response, redirects = PatronAdapter.follow_redirects(req)

              if webmock_response
                # Like Patron, with the body in the file only
                res = PatronAdapter.build_patron_response(webmock_response, default_response_charset, req.url, redirects, with_body: false)
                File.open(path, "wb") { |f| f.write(webmock_response.body) }
                PatronAdapter.invoke_callbacks(request_signature, webmock_response)
                res
              else
                res = if redirects > 0 && req.max_redirects == 0
                  download_at_redirect_limit(req, path, redirects)
                else
                  super(req, path)
                end
                PatronAdapter.handle_real_response(req, request_signature, res, redirects)
                res
              end
            end

            # Read the headers before copying bytes, as libcurl does when it
            # enforces the limit itself. A final response still streams to disk.
            def download_at_redirect_limit(req, path, redirects)
              File.open(path, "wb") do |file|
                stream = run_stream(req) do |head|
                  PatronAdapter.check_redirect_limit(head, redirects)
                  IO.copy_stream(head, file)
                end
                stats = stream.__send__(:receipt)
                response_class.new(url: stats.url, status: stats.status, redirect_count: stats.redirect_count,
                  header_data: stream.__send__(:header_data), body: nil,
                  default_charset: default_response_charset, timings: stats.timings)
              end
            end
          else
            private

            # Before 1.1 Patron wrote straight to a path in C and returned the
            # headers afterwards. Stage only the last allowed hop in this case.
            def download_at_redirect_limit(req, path, redirects)
              require 'tempfile'
              begin
                output = File.open(path, "wb")
              rescue SystemCallError
                raise ArgumentError, "Unable to open specified file."
              end
              Tempfile.create("webmock-patron") do |staged|
                staged.close
                download = req.dup
                download.file_name = staged.path
                begin
                  response = yield download
                rescue ::Patron::Error
                  # Keep partial downloads when the transfer itself failed.
                  IO.copy_stream(staged.path, output)
                  raise
                end
                PatronAdapter.check_redirect_limit(response, redirects)
                IO.copy_stream(staged.path, output)
                response
              end
            ensure
              output&.close
            end
          end
        end

        # Stands in for the Patron::ResponseStream that Patron::Session#stream
        # yields, reading a stubbed body
        class StubbedResponseStream
          CHUNK_SIZE = 64 * 1024

          HEAD_READERS = [:url, :status, :status_line, :redirect_count, :headers,
                          :charset, :ok?, :error?, :content_length, :content_type, :sized?].freeze

          HEAD_READERS.each do |name|
            define_method(name) { @head.public_send(name) } if ::Patron::Response.method_defined?(name)
          end

          def initialize(head, body)
            @head = head
            @body = body
            @closed = false
          end

          def read(length = nil, outbuf = nil)
            ensure_open!
            @body.read(length, outbuf)
          end

          def readpartial(maxlen, outbuf = nil)
            ensure_open!
            @body.readpartial(maxlen, outbuf)
          end

          def each
            return enum_for(:each) unless block_given?
            ensure_open!
            while (chunk = @body.read(CHUNK_SIZE))
              yield chunk
            end
            self
          end

          def each_line(&block)
            return enum_for(:each_line) unless block
            ensure_open!
            @body.each_line(&block)
            self
          end

          def drain!
            ensure_open!
            @body.read.bytesize
          end

          def eof?
            ensure_open!
            @body.eof?
          end
          alias eof eof?

          def close
            @closed = true
            nil
          end

          def closed?
            @closed
          end

          def inspect
            "#<#{self.class.name} @status_line='#{status_line}'#{' (closed)' if @closed}>"
          end

          private

          def ensure_open!
            raise IOError, "closed stream" if @closed
          end
        end

        def self.enable!
          Patron.send(:remove_const, :Session)
          Patron.send(:const_set, :Session, WebMockPatronSession)
        end

        def self.disable!
          Patron.send(:remove_const, :Session)
          Patron.send(:const_set, :Session, OriginalPatronSession)
        end

        def self.handle_file_name(req, webmock_response)
          if req.action == :get && req.file_name
            begin
              File.open(req.file_name, "w") do |f|
                f.write webmock_response.body
              end
            rescue Errno::EACCES
              raise ArgumentError.new("Unable to open specified file.")
            end
          end
        end

        def self.build_request_signature(req, redirected: false)
          uri = WebMock::Util::URI.heuristic_parse(req.url)
          # libcurl keeps the fragment in the effective URL but omits it from the request.
          uri.fragment = nil if redirected
          uri.path = uri.normalized_path.gsub("[^:]//","/")

          if [:put, :post, :patch].include?(req.action)
            data = req.upload_data
            path = req.file_name || (data.to_path if data.respond_to?(:to_path))
            if path
              if !File.exist?(path) || !File.readable?(path)
                raise ArgumentError.new("Unable to open specified file.")
              end
              request_body = if !File.file?(path)
                # Leave a named pipe or device for Patron to open.
                path.to_s
              elsif req.file_name
                # Keep the encoding used by existing post_file and put_file stubs.
                File.read(path)
              else
                File.binread(path)
              end
            elsif data.respond_to?(:read) && STREAMS_IO_UPLOADS
              request_body = WebMock::Util::UploadBody.read(data, req.headers)
            elsif data
              # A multipart post keeps its form fields as a Hash. The copy
              # lets stubs and callbacks still receive the caller's Hash.
              request_body = data.is_a?(Hash) ? data.dup : data.to_s
            else
              raise ArgumentError.new("Must provide either data or a filename when doing a PUT or POST")
            end
          end

          # A copy, so the Authorization header added below for matching is
          # not sent with a real request
          headers = req.headers.transform_keys(&:to_s)

          if req.credentials
            headers['Authorization'] = WebMock::Util::Headers.basic_auth_header(req.credentials)
          end

          request_signature = WebMock::RequestSignature.new(
            req.action,
            uri.to_s,
            body: request_body,
            headers: headers,
            proxy: WebMock::Util::Proxy.curl(req.proxy, proxytype: req.proxy_type)
          )
          request_signature
        end

        def self.build_patron_response(webmock_response, default_response_charset, url, redirects, with_body: true)
          raise ::Patron::TimeoutError if webmock_response.should_timeout
          webmock_response.raise_error_if_any

          header_data = build_header_data(webmock_response)

          if PATRON_RESPONSE_TAKES_KEYWORDS
            ::Patron::Response.new(
              url: url.dup,
              status: webmock_response.status[0],
              redirect_count: redirects,
              header_data: header_data,
              body: with_body ? webmock_response.body.dup : nil,
              default_charset: default_response_charset
            )
          else
            ::Patron::Response.new(
              url.dup,
              webmock_response.status[0],
              redirects,
              header_data,
              webmock_response.body.dup,
              default_response_charset
            )
          end
        end

        # Register every hop separately so that the usual stub matching,
        # request history and network policy also apply to the target.
        def self.follow_redirects(req)
          redirects = 0
          limit = req.max_redirects
          deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + req.timeout if req.timeout.to_f > 0
          redirect_message = nil
          loop do
            signature, response, body = register_request(req, redirect_message)
            location = response && redirect_location(response.status[0], response.headers)
            if limit == 0 || location.nil?
              return req, signature, response, redirects, body
            end

            raise ::Patron::TimeoutError if response.should_timeout
            response.raise_error_if_any
            invoke_callbacks(signature, response)
            if redirects == limit
              raise ::Patron::TooManyRedirects, "Maximum (#{limit}) redirects followed"
            end

            url = Addressable::URI.parse(req.url)
            url = Addressable::URI.parse("http://#{req.url}") unless url.host
            target = resolve_redirect(url, location)
            redirect_message = "Patron followed a #{response.status[0]} redirect from #{url} to #{target}."
            req = req.dup
            if deadline
              remaining = deadline - Process.clock_gettime(Process::CLOCK_MONOTONIC)
              raise ::Patron::TimeoutError if remaining <= 0
              req.timeout = remaining
            end
            req.url = target.to_s
            if target.origin != url.origin
              req.username = req.password = nil
              req.headers = req.headers.reject do |key, _|
                %w[authorization cookie host].include?(key.to_s.downcase)
              end
            end
            apply_redirect_method(req, response.status[0])
            redirects += 1
            req.max_redirects = limit - redirects if limit > 0
          end
        end

        def self.resolve_redirect(base, location)
          target = base.join(location.strip)
          target.scheme = target.scheme.downcase
          unless %w[http https].include?(target.scheme)
            raise ::Patron::UnsupportedProtocol, "Unsupported redirect protocol"
          end
          if target.host.to_s.empty? || target.host.include?(" ") || target.port.to_i > 65535
            raise ::Patron::URLFormatError, "Invalid redirect URL"
          end
          # libcurl escapes the Location before following it. Preserve existing
          # escapes and separators, as well as the order of query parameters.
          target.path = Addressable::URI.encode_component(target.path, /[ \x80-\xff]/n)
          target.path = "/" if target.path.empty?
          if target.query
            target.query = Addressable::URI.encode_component(target.query.tr(" ", "+"), /[\x80-\xff]/n)
          end
          target.fragment = Addressable::URI.encode_component(target.fragment, /[ \x80-\xff]/n)
          target
        rescue Addressable::URI::InvalidURIError => error
          raise ::Patron::URLFormatError, error.message
        end

        def self.redirect_location(status, headers)
          return unless (300..399).cover?(status) && headers
          # Older Patron versions expose real headers in a case-sensitive Hash.
          field = headers.find { |name, _| name.casecmp?("Location") }
          location = Array(field.last).first if field
          location unless location.to_s.empty?
        end

        def self.apply_redirect_method(req, status)
          return unless [301, 302, 303].include?(status)
          return if req.action == :head
          # The file_name of a GET is the download path, not an upload
          return unless req.upload_data || (req.action != :get && (req.file_name || req.multipart))

          # Patron 1.2 keeps non-POST bodies on 301/302. libcurl also resends
          # file and IO uploads on these statuses, even for POST.
          if status != 303
            return if req.action != :post && KEEPS_NON_POST_BODY_ON_301_302
            io_upload = STREAMS_IO_UPLOADS && req.upload_data.respond_to?(:read)
            return if !req.multipart && (req.file_name || req.upload_data.respond_to?(:to_path) || io_upload)
          end

          # Before Patron used CURLFOLLOW_OBEYCODE, libcurl kept the custom
          # method name even when it discarded the body.
          req.action = :get if USES_CURLFOLLOW_OBEYCODE
          req.file_name = nil
          req.multipart = false
          req.upload_data = [:post, :put, :patch].include?(req.action) ? "" : nil
          req.headers = req.headers.reject { |key, _| %w[content-length transfer-encoding].include?(key.to_s.downcase) }
        end

        # Records the request and returns its signature with the stubbed
        # response, which is nil when a real request is allowed
        def self.register_request(req, redirect_message)
          recorded = build_request_signature(req, redirected: !redirect_message.nil?)
          request_signature = recorded
          if recorded.body && !req.file_name && req.upload_data && !req.upload_data.equal?(recorded.body)
            request_signature = recorded.with_upload_body(req.upload_data)
          end

          webmock_response = WebMock::StubRegistry.instance.response_for_request(
            request_signature, record: recorded)
          if webmock_response.nil? && !WebMock.net_connect_allowed_for_request?(request_signature)
            raise WebMock::NetConnectNotAllowedError.new(request_signature, redirect_message)
          end

          [request_signature, webmock_response, recorded.body]
        end

        def self.invoke_callbacks(request_signature, webmock_response)
          WebMock::CallbackRegistry.invoke_callbacks(
            {lib: :patron}, request_signature, webmock_response)
        end

        def self.check_redirect_limit(response, redirects)
          if redirect_location(response.status, response.headers)
            raise ::Patron::TooManyRedirects, "Maximum (#{redirects}) redirects followed"
          end
        end

        def self.handle_real_response(req, request_signature, patron_response, redirects)
          if redirects > 0
            # A zero limit tells Patron to return a redirect without following
            # it. When stubbed hops used up the budget, that redirect is an error.
            check_redirect_limit(patron_response, redirects) if req.max_redirects == 0
            # Patron only counts the hops after the last stub. A stream's
            # receipt also reads this counter when the block finishes.
            patron_response.instance_variable_set(:@redirect_count, patron_response.redirect_count + redirects)
          end
          return unless WebMock::CallbackRegistry.any_callbacks?

          WebMock::CallbackRegistry.invoke_callbacks(
            {lib: :patron, real_request: true}, request_signature,
              build_webmock_response(patron_response))
        end

        # Callbacks run before the block, so they also run when it leaves
        # before the end of the body
        def self.stream_stubbed_response(webmock_response, request_signature, default_response_charset, uploaded_bytes, url, redirects)
          head = build_patron_response(webmock_response, default_response_charset, url, redirects, with_body: false)
          invoke_callbacks(request_signature, webmock_response)
          # Kept out of the stream, so the stream has only the methods of
          # Patron::ResponseStream
          body = StringIO.new(webmock_response.body.to_s.b)
          stream = StubbedResponseStream.new(head, body)
          begin
            yield stream
          ensure
            stream.close
          end

          ::Patron::TransferStats.new(
            url: head.url,
            status: head.status,
            redirect_count: head.redirect_count,
            header_data: build_header_data(webmock_response),
            downloaded_bytes: body.pos,
            uploaded_bytes: uploaded_bytes,
            timings: {},
            complete: body.eof?,
            default_charset: default_response_charset
          )
        end

        def self.build_header_data(webmock_response)
          header_fields = (webmock_response.headers || []).map { |(k, vs)| Array(vs).map { |v| "#{k}: #{v}" } }.flatten
          status_line   = "HTTP/1.1 #{webmock_response.status[0]} #{webmock_response.status[1]}"
          ([status_line] + header_fields).join("\r\n")
        end

        # Takes a Patron::Response, or the Patron::ResponseStream of a streamed
        # request, whose body is not read here
        def self.build_webmock_response(patron_response)
          webmock_response = WebMock::Response.new
          reason = patron_response.status_line.
            scan(%r(\AHTTP/(\d+(?:\.\d+)?)\s+(\d\d\d)\s*([^\r\n]+)?))[0][2]
          webmock_response.status = [patron_response.status, reason]
          webmock_response.body = patron_response.body if patron_response.respond_to?(:body)
          webmock_response.headers = patron_response.headers
          webmock_response
        end
      end
    end
  end
end
