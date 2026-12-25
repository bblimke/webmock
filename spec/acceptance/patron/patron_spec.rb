require 'spec_helper'
require 'acceptance/webmock_shared'

unless RUBY_PLATFORM =~ /java/
  require 'acceptance/patron/patron_spec_helper'
  require 'tmpdir'
  require 'fileutils'
  require 'socket'

  describe "Patron" do
    include PatronSpecHelper

    include_examples "with WebMock", :literal_symbol_headers

    describe "when custom functionality is used" do
      before(:each) do
        @sess = Patron::Session.new
        @sess.base_url = "http://www.example.com"
      end

      after(:each) do
        WebMock.disable_net_connect!
        WebMock.reset_callbacks
      end

      let(:real_statuses) { [] }

      # Allows real requests and records the status of each one
      def real_session
        WebMock.allow_net_connect!
        WebMock.after_request(real_requests_only: true) { |_, response| real_statuses << response.status }
        Patron::Session.new.tap { |sess| sess.base_url = "http://#{WebMockServer.instance.host_with_port}/" }
      end

      it "should allow stubbing PATCH request with body" do
        stub_request(:patch, "http://www.example.com/")
          .with(body: "abc")

        @sess.patch('/', "abc")
      end

      describe "stubbed redirects" do
        include LocalHTTPServer

        def redirect_chain(status)
          replies = ["HTTP/1.1 #{status} Redirect\r\nLocation: /destination\r\nContent-Length: 0\r\nConnection: close\r\n\r\n",
                     LocalHTTPServer::EMPTY_RESPONSE]
          capture_requests(2, response: ->(socket) { socket.write(replies.shift) }) do |port|
            native = WebMock::HttpLibAdapters::PatronAdapter::OriginalPatronSession.new
            yield native, "http://127.0.0.1:#{port}/source"
          end.last
        end

        before do
          stub_request(:get, "www.example.com/a").to_return(status: 302, headers: {"Location" => "/b"})
          stub_request(:get, "www.example.com/b").to_return(status: 301, headers: {"Location" => "c"})
          stub_request(:get, "www.example.com/c").to_return(body: "done")
        end

        it "returns the final URL and counts each hop" do
          response = @sess.get("/a")
          expect(response.url).to eq("http://www.example.com/c")
          expect(response.redirect_count).to eq(2)
          expect(response.body).to eq("done")
          expect(a_request(:get, "www.example.com/b")).to have_been_made.once
        end

        it "returns the first response when following redirects is disabled" do
          @sess.max_redirects = 0
          response = @sess.get("/a")
          expect(response.status).to eq(302)
          expect(response.url).to eq("http://www.example.com/a")
          expect(a_request(:get, "www.example.com/b")).not_to have_been_made
        end

        it "stops before requesting a URL beyond the redirect limit" do
          @sess.max_redirects = 1
          expect { @sess.get("/a") }.to raise_error(Patron::TooManyRedirects)
          expect(a_request(:get, "www.example.com/c")).not_to have_been_made
        end

        [301, 302, 303, 307, 308].each do |status|
          [:post, :put, :patch].each do |method|
            it "sends the same method and body as Patron after a #{status} for #{method.upcase}" do
              head, body = redirect_chain(status) { |session, url| session.public_send(method, url, "sample") }
              stub_request(method, "#{@sess.base_url}/source").to_return(status: status, headers: {"Location" => "/destination"})
              destination = stub_request(head.split.first.downcase.to_sym, "#{@sess.base_url}/destination").with(body: body)
              @sess.public_send(method, "/source", "sample")
              expect(destination).to have_been_requested.once
            end
          end
        end

        it "resends a file after a 302 the same way as Patron" do
          Dir.mktmpdir do |dir|
            path = File.join(dir, "upload")
            File.binwrite(path, "sample")
            begin
              head, body = redirect_chain(302) { |session, url| session.post_file(url, path) }
            rescue Patron::Error => error
              raise unless error.message.include?("necessary data rewind")
              skip "This Patron version cannot resend the file after the redirect"
            end
            stub_request(:post, "#{@sess.base_url}/source").to_return(status: 302, headers: {"Location" => "/destination"})
            destination = stub_request(head.split.first.downcase.to_sym, "#{@sess.base_url}/destination").with(body: body)
            @sess.post_file("/source", path)
            expect(destination).to have_been_requested.once
          end
        end

        # Older Patron releases parse a host with a port as an opaque URI
        # and reject it before the request reaches the adapter.
        bases = ["app.test"]
        bases << "localhost:3000" if Patron::Session.public_method_defined?(:stream)
        bases.each do |base|
          it "follows a relative Location with a fragment from #{base}" do
            @sess.base_url = base
            stub_request(:get, "#{base}/old").to_return(status: 302, headers: {"Location" => "/docs#install"})
            stub_request(:get, "#{base}/docs").to_return(body: "docs")
            response = @sess.get("/old")
            expect(response.body).to eq("docs")
            expect(response.url).to eq("http://#{base}/docs#install")
          end
        end

        it "accepts an uppercase scheme in Location" do
          stub_request(:get, "#{@sess.base_url}/old").to_return(status: 302, headers: {"Location" => "HTTP://example.org/new"})
          stub_request(:get, "http://example.org/new").to_return(body: "new")
          expect(@sess.get("/old").body).to eq("new")
        end

        it "escapes a Location before sending it to a real destination" do
          heads = capture_request_heads do |port|
            target = "http://127.0.0.1:#{port}/my résumé%2Ffile.pdf?q=a b&tag=2&tag=1"
            stub_request(:get, "#{@sess.base_url}/old").to_return(status: 302, headers: {"Location" => target})
            @sess.get("/old")
          end
          expect(heads.first.lines.first).to eq("GET /my%20r%C3%A9sum%C3%A9%2Ffile.pdf?q=a+b&tag=2&tag=1 HTTP/1.1\r\n")
        end

        it "raises a Patron error for a malformed redirect destination" do
          stub_request(:get, "#{@sess.base_url}/old").to_return(status: 302, headers: {"Location" => "http://"})
          expect { @sess.get("/old") }.to raise_error(Patron::URLFormatError)
        end

        it "uses the transfer timeout when following an unlimited chain of stubbed redirects" do
          @sess.max_redirects = -1
          @sess.timeout = 1
          # Let the first stub consume the timeout without delaying the suite.
          allow(Process).to receive(:clock_gettime).and_call_original
          allow(Process).to receive(:clock_gettime).with(Process::CLOCK_MONOTONIC).and_return(10.0, 11.1)
          expect { @sess.get("/a") }.to raise_error(Patron::TimeoutError)
          expect(a_request(:get, "#{@sess.base_url}/b")).not_to have_been_made
        end

        it "names the redirect that led to a missing stub" do
          stub_request(:get, "#{@sess.base_url}/c").to_return(status: 303, headers: {"Location" => "/missing"})
          WebMock.disable_net_connect! do
            expect { @sess.get("/a") }.to raise_error(WebMock::NetConnectNotAllowedError,
              /Patron followed a 303 redirect from http:\/\/www\.example\.com\/c to http:\/\/www\.example\.com\/missing\./)
            expect { @sess.get("/missing") }.to raise_error(WebMock::NetConnectNotAllowedError) { |e|
              expect(e.message).not_to include("Patron followed")
            }
          end
        end

        it "returns a real response when the last permitted redirect reaches its destination" do
          @sess.max_redirects = 1
          capture_requests do |port|
            stub_request(:get, "#{@sess.base_url}/old").to_return(status: 302, headers: {"Location" => "http://127.0.0.1:#{port}/new"})
            response = @sess.get("/old")
            expect(response.status).to eq(200)
            expect(response.redirect_count).to eq(1)
          end
        end

        def download_after_last_redirect(response)
          @sess.max_redirects = 1
          capture_requests(response: response) do |port|
            stub_request(:get, "#{@sess.base_url}/old").to_return(status: 302, headers: {"Location" => "http://127.0.0.1:#{port}/new"})
            Dir.mktmpdir do |dir|
              path = File.join(dir, "download")
              File.binwrite(path, "old contents")
              yield path
            end
          end
        end

        it "leaves the download empty when a real response exceeds the redirect limit" do
          reply = "HTTP/1.1 302 Found\r\nLocation: /one-too-many\r\nContent-Length: 13\r\nConnection: close\r\n\r\nredirect body"
          download_after_last_redirect(reply) do |path|
            expect { @sess.get_file("/old", path) }.to raise_error(Patron::TooManyRedirects)
            expect(File.binread(path)).to eq("")
          end
        end

        it "writes the final response when a download uses exactly the allowed number of redirects" do
          body = "file contents\x00\xff".b
          reply = "HTTP/1.1 200 OK\r\nContent-Length: #{body.bytesize}\r\nConnection: close\r\n\r\n".b + body
          download_after_last_redirect(reply) do |path|
            expect(@sess.get_file("/old", path).redirect_count).to eq(1)
            expect(File.binread(path)).to eq(body)
          end
        end

        it "keeps partial file contents when the final response ends early" do
          reply = "HTTP/1.1 200 OK\r\nContent-Length: 99\r\nConnection: close\r\n\r\npartial contents"
          download_after_last_redirect(reply) do |path|
            expect { @sess.get_file("/old", path) }.to raise_error(Patron::PartialFileError)
            expect(File.binread(path)).to eq("partial contents")
          end
        end

        [:get, :get_stream].each do |method|
          next unless Patron::Session.public_method_defined?(method)
          it "enforces the redirect limit when #{method} reaches a real server after the last allowed hop" do
            @sess.max_redirects = 1
            reply = "HTTP/1.1 302 Found\r\nlocation: /one-too-many\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
            capture_requests(response: reply) do |port|
              stub_request(:get, "#{@sess.base_url}/old").to_return(status: 302, headers: {"Location" => "http://127.0.0.1:#{port}/new"})
              expect {
                @sess.public_send(method, "/old") { raise "unexpected stream" }
              }.to raise_error(Patron::TooManyRedirects)
            end
          end
        end
      end

      describe "file requests" do

        before(:each) do
          @dir_path = Dir.mktmpdir('webmock-')
          @file_path = File.join(@dir_path, "webmock_temp_test_file")
          FileUtils.rm_rf(@file_path) if File.exist?(@file_path)
        end

        after(:each) do
          FileUtils.rm_rf(@dir_path) if File.exist?(@dir_path)
        end

        it "should work with get_file" do
          stub_request(:get, "www.example.com").to_return(body: "abc")
          @sess.get_file("/", @file_path)
          expect(File.read(@file_path)).to eq("abc")
        end

        it "should raise NetConnectNotAllowedError for an unstubbed get_file" do
          expect {
            @sess.get_file("/", @file_path)
          }.to raise_error(WebMock::NetConnectNotAllowedError)
        end

        it "should make a real get_file request when net connect is allowed" do
          sess = real_session
          sess.get_file("/", @file_path)
          expect(File.read(@file_path)).to eq("hello world")
          expect(real_statuses).to eq([[200, "OK"]])
          expect(a_request(:get, sess.base_url)).to have_been_made.once
        end

        if Patron::Session.public_method_defined?(:stream)
          it "should raise same error as Patron if file is not writable for get request" do
            stub_request(:get, "www.example.com")

            allow(File).to receive(:open).and_call_original
            allow(File).to receive(:open).with(@file_path, "wb").and_raise(Errno::EACCES)

            expect {
              @sess.get_file("/", @file_path)
            }.to raise_error(Errno::EACCES)
          end

          it "should match the stub for get_file" do
            stub_request(:get, "www.example.com").to_return(status: [201, "Created"], body: "abc")
            response = @sess.get_file("/", @file_path)
            expect(response.status).to eq(201)
            expect(a_request(:get, "www.example.com")).to have_been_made.once
          end

          it "should return a response without a body for get_file, as Patron does" do
            stub_request(:get, "www.example.com").to_return(body: "abc")
            response = @sess.get_file("/", @file_path)
            expect(response.body).to be_nil
            expect(File.read(@file_path)).to eq("abc")
          end

          it "should match the stub for a GET request with the file option" do
            stub_request(:get, "www.example.com").to_return(body: "abc")
            @sess.request(:get, "/", {}, file: @file_path)
            expect(File.read(@file_path)).to eq("abc")
          end
        else
          it "should raise same error as Patron if file is not readable for get request" do
            stub_request(:get, "www.example.com")

            allow(File).to receive(:open).and_call_original
            allow(File).to receive(:open).with(@file_path, "w").and_raise(Errno::EACCES)

            expect {
              @sess.get_file("/", @file_path)
            }.to raise_error(ArgumentError, "Unable to open specified file.")

          end
        end

        it "records the whole file when the request body has a path" do
          contents = "abc\xFF".b
          File.binwrite(@file_path, contents)
          File.open(@file_path, "rb") do |file|
            stub = stub_request(:post, "www.example.com").with(body: contents) { |req| req.body.equal?(file) }
            stub.to_return { |req| {body: req.body.path} }
            file.read(1)
            expect(@sess.post("/", file).body).to eq(@file_path)
            assert_requested(stub)
            expect(file.pos).to eq(1)
          end
          expect(executed_requests.last.body).to eq(contents)
        end

        it "matches an upload file by class" do
          File.write(@file_path, "payload")
          stub = stub_request(:post, "www.example.com").with(body: File).to_return(body: "matched")
          File.open(@file_path, "rb") { |file| expect(@sess.post("/", file).body).to eq("matched") }
          assert_requested(stub)
        end

        it "should work with put_file" do
          File.open(@file_path, "w") {|f| f.write "abc"}
          stub_request(:put, "www.example.com").with(body: "abc")
          @sess.put_file("/", @file_path)
        end

        it "matches a post_file stub against the text read from the file" do
          File.write(@file_path, "café")
          contents = File.read(@file_path)
          stub_request(:post, "www.example.com").with(body: contents)
          @sess.post_file("/", @file_path)
          expect(executed_requests.last.body.encoding).to eq(contents.encoding)
        end

        it "should work with post_file" do
          File.open(@file_path, "w") {|f| f.write "abc"}
          stub_request(:post, "www.example.com").with(body: "abc")
          @sess.post_file("/", @file_path)
        end

        it "records the form fields of a multipart post without a file" do
          fields = {"a" => "1"}
          stub = stub_request(:post, "www.example.com").with { |req| req.body.equal?(fields) }
          @sess.post_multipart("/", fields, nil)
          assert_requested(stub)
          expect(executed_requests.last.body).to eq({"a" => "1"})
        end

        it "should raise same error as Patron if file is not readable for post request" do
          stub_request(:post, "www.example.com").with(body: "abc")
          expect {
            @sess.post_file("/", "/path/to/non/existing/file")
          }.to raise_error(ArgumentError, "Unable to open specified file.")
        end

      end

      if Patron::Session.public_method_defined?(:stream)
        describe "streamed requests" do
          it "should yield the stubbed head and body" do
            stub_request(:get, "www.example.com/stream").
              to_return(status: [201, "Created"], headers: {"Content-Type" => "text/plain"}, body: "abcdef")

            chunks = []
            stats = @sess.get_stream("/stream") do |stream|
              expect(stream.status).to eq(201)
              expect(stream.status_line).to eq("HTTP/1.1 201 Created")
              expect(stream.headers["Content-Type"]).to eq("text/plain")
              expect(stream.content_type).to eq("text/plain")
              chunks << stream.readpartial(4)
              chunks << stream.read
              expect(stream.eof?).to be(true)
            end

            expect(chunks).to eq(["abcd", "ef"])
            expect(stats).to be_a(Patron::TransferStats)
            expect(stats.status).to eq(201)
            expect(stats.headers["Content-Type"]).to eq("text/plain")
            expect(stats.downloaded_bytes).to eq(6)
            expect(stats.complete?).to be(true)
          end

          it "should yield the stubbed body in chunks and lines" do
            stub_request(:get, "www.example.com").to_return(body: "a\nb\nc")
            chunks = []
            lines = []
            @sess.get_stream("/") { |stream| stream.each { |chunk| chunks << chunk } }
            @sess.get_stream("/") { |stream| stream.each_line { |line| lines << line } }
            expect(chunks).to eq(["a\nb\nc"])
            expect(lines).to eq(["a\n", "b\n", "c"])
          end

          it "should report a stubbed body left unread as incomplete" do
            stub_request(:get, "www.example.com").to_return(body: "abcdef")
            stats = @sess.get_stream("/") { |stream| stream.read(2) }
            expect(stats.downloaded_bytes).to eq(2)
            expect(stats.complete?).to be(false)
          end

          it "should report a drained body as complete" do
            stub_request(:get, "www.example.com").to_return(body: "abcdef")
            drained = nil
            stats = @sess.get_stream("/") { |stream| drained = stream.drain! }
            expect(drained).to eq(6)
            expect(stats.complete?).to be(true)
          end

          it "should yield a stream with the public methods of Patron::ResponseStream" do
            stub_request(:get, "www.example.com")
            stream_methods = nil
            @sess.get_stream("/") { |stream| stream_methods = stream.public_methods - Object.public_instance_methods }
            expect(stream_methods).to match_array(Patron::ResponseStream.public_instance_methods - Object.public_instance_methods)
          end

          if Patron::ResponseStream.public_method_defined?(:sized?)
            it "should tell whether the stubbed head announced the body length" do
              stub_request(:get, "www.example.com/sized").to_return(headers: {"Content-Length" => "3"}, body: "abc")
              stub_request(:get, "www.example.com/unsized").to_return(body: "abc")
              sized = []
              @sess.get_stream("/sized") { |stream| sized << stream.sized? }
              @sess.get_stream("/unsized") { |stream| sized << stream.sized? }
              expect(sized).to eq([true, false])
            end
          end

          it "should close the stream when the block ends" do
            stub_request(:get, "www.example.com").to_return(body: "abc")
            stream = nil
            @sess.get_stream("/") { |s| stream = s }
            expect(stream.closed?).to be(true)
            expect { stream.read }.to raise_error(IOError)
          end

          it "should match the request body of post_stream" do
            stub_request(:post, "www.example.com").with(body: "abc").to_return(body: "def")
            body = nil
            stats = @sess.post_stream("/", "abc") { |stream| body = stream.read }
            expect(body).to eq("def")
            expect(stats.uploaded_bytes).to eq(3)
          end

          it "counts uploaded bytes when a stub matches the original stream" do
            data = StringIO.new("payload")
            data.read(1)
            stub = stub_request(:post, "www.example.com").with(body: "ayload") { |req| req.body.equal?(data) }
            stats = @sess.post_stream("/", data) { |stream| stream.drain! }
            expect(stats.uploaded_bytes).to eq(6)
            expect(data.pos).to eq(1)
            assert_requested(stub)
          end

          it "should raise Patron::TimeoutError for a stubbed timeout" do
            stub_request(:get, "www.example.com").to_timeout
            expect {
              @sess.get_stream("/") { |stream| stream.read }
            }.to raise_error(Patron::TimeoutError)
          end

          it "should raise the stubbed exception" do
            stub_request(:get, "www.example.com").to_raise(Patron::ConnectionFailed)
            expect {
              @sess.get_stream("/") { |stream| stream.read }
            }.to raise_error(Patron::ConnectionFailed)
          end

          it "should raise NetConnectNotAllowedError for an unstubbed request" do
            expect {
              @sess.get_stream("/") { |stream| stream.read }
            }.to raise_error(WebMock::NetConnectNotAllowedError)
          end

          it "should match the headers and query of a streamed request" do
            stub_request(:get, "www.example.com/events").
              with(query: {"a" => "1"}, headers: {"Accept" => "text/event-stream"}).
              to_return(body: "data: x\n\n")
            body = nil
            @sess.get_stream("/events", {"Accept" => "text/event-stream"}, query: {a: 1}) { |stream| body = stream.read }
            expect(body).to eq("data: x\n\n")
          end

          it "should invoke after_request callbacks with the stubbed response" do
            stub_request(:get, "www.example.com").to_return(body: "abc")
            responses = []
            WebMock.after_request { |_, response| responses << response }
            @sess.get_stream("/") { |stream| stream.read }
            expect(responses.map(&:body)).to eq(["abc"])
          end

          it "should close the stream and invoke callbacks when the block breaks" do
            stub_request(:get, "www.example.com").to_return(body: "abc")
            callbacks = 0
            WebMock.after_request { callbacks += 1 }
            stream = nil
            @sess.get_stream("/") do |s|
              stream = s
              break
            end
            expect(stream.closed?).to be(true)
            expect(callbacks).to eq(1)
            expect(a_request(:get, "www.example.com")).to have_been_made.once
          end

          it "should close the stream and invoke callbacks when the block raises" do
            stub_request(:get, "www.example.com").to_return(body: "abc")
            callbacks = 0
            WebMock.after_request { callbacks += 1 }
            stream = nil
            expect {
              @sess.get_stream("/") do |s|
                stream = s
                raise ArgumentError, "boom"
              end
            }.to raise_error(ArgumentError, "boom")
            expect(stream.closed?).to be(true)
            expect(callbacks).to eq(1)
          end

          it "should make a real request when net connect is allowed" do
            body = nil
            stats = real_session.get_stream("/") { |stream| body = stream.read }
            expect(body).to eq("hello world")
            expect(stats.complete?).to be(true)
            expect(real_statuses).to eq([[200, "OK"]])
          end

          it "should invoke callbacks for a real request when the block breaks" do
            real_session.get_stream("/") { break }
            expect(real_statuses).to eq([[200, "OK"]])
          end
        end
      end

      describe "real requests with credentials" do
        include LocalHTTPServer

        # Serves one request and returns the head that the session sent
        def request_head_sent_by
          capture_request_heads do |port|
            sess = Patron::Session.new
            sess.base_url = "http://127.0.0.1:#{port}"
            sess.username = "user"
            sess.password = "pass"
            sess.auth_type = :digest
            yield sess
          end.first
        end

        it "should not add a Basic Authorization header to the request" do
          head = request_head_sent_by { |sess| sess.get("/") }
          expect(head).not_to match(/^Authorization:/i)
        end

        if Patron::Session.public_method_defined?(:stream)
          it "should not add a Basic Authorization header to a get_file request" do
            Dir.mktmpdir("webmock-") do |dir|
              head = request_head_sent_by { |sess| sess.get_file("/", File.join(dir, "file")) }
              expect(head).not_to match(/^Authorization:/i)
            end
          end
        end
      end

      describe "handling errors same way as patron" do
        it "should raise error if put request has neither upload_data nor file_name" do
          stub_request(:post, "www.example.com")
          expect {
            @sess.post("/", nil)
          }.to raise_error(ArgumentError, "Must provide either data or a filename when doing a PUT or POST")
        end
      end

      it "should work with WebDAV copy request" do
        stub_request(:copy, "www.example.com/abc").with(headers: {'Destination' => "/def"})
        @sess.copy("/abc", "/def")
      end

      describe "handling encoding same way as patron" do
        around(:each) do |example|
          @encoding = Encoding.default_internal
          Encoding.default_internal = "UTF-8"
          example.run
          Encoding.default_internal = @encoding
        end

        it "should not encode body with default encoding" do
          stub_request(:get, "www.example.com").
            to_return(body: "Øl")

          expect(@sess.get("").body.encoding).to eq(Encoding::ASCII_8BIT)
          expect(@sess.get("").inspectable_body.encoding).to eq(Encoding::UTF_8)
        end

        it "should not encode body to default internal" do
          stub_request(:get, "www.example.com").
            to_return(headers: {'Content-Type' => 'text/html; charset=iso-8859-1'},
                      body: "Øl".encode("iso-8859-1"))

          expect(@sess.get("").body.encoding).to eq(Encoding::ASCII_8BIT)
          expect(@sess.get("").decoded_body.encoding).to eq(Encoding.default_internal)
        end
      end
    end

    describe "proxy matching" do
      before(:each) do
        WebMock.disable_net_connect!
        WebMock.reset!
      end

      it "matches a scheme-less proxy address" do
        url = "http://www.example.com/"
        stub_request(:get, url).with(proxy: "http://10.0.0.1:3128")
        client = Patron::Session.new
        client.proxy = "10.0.0.1:3128"
        client.get("http://www.example.com/")
        assert_requested(:get, url, proxy: {host: "10.0.0.1", port: "3128"})
      end

      it "should match request with correct proxy" do
        stub_request(:get, "www.example.com").with(
          proxy: {"host" => "proxy.example.com", "port" => 8080}
        ).to_return(body: "proxied")

        sess = Patron::Session.new
        sess.base_url = "http://www.example.com"
        sess.proxy = "http://proxy.example.com:8080"
        sess.timeout = 10
        sess.connect_timeout = 10
        response = sess.get("/")
        expect(response.body).to eq("proxied")
      end

      it "should not match request with wrong proxy" do
        stub_request(:get, "www.example.com").with(
          proxy: {"host" => "other-proxy.example.com", "port" => 8080}
        )

        sess = Patron::Session.new
        sess.base_url = "http://www.example.com"
        sess.proxy = "http://proxy.example.com:8080"
        sess.timeout = 10
        sess.connect_timeout = 10
        expect {
          sess.get("/")
        }.to raise_error(WebMock::NetConnectNotAllowedError)
      end

      it "should match request without proxy when proxy pattern is nil" do
        stub_request(:get, "www.example.com").with(proxy: nil).to_return(body: "direct")

        sess = Patron::Session.new
        sess.base_url = "http://www.example.com"
        sess.timeout = 10
        sess.connect_timeout = 10
        response = sess.get("/")
        expect(response.body).to eq("direct")
      end

      it "should match request with proxy when no proxy pattern is specified" do
        stub_request(:get, "www.example.com").to_return(body: "any")

        sess = Patron::Session.new
        sess.base_url = "http://www.example.com"
        sess.proxy = "http://proxy.example.com:8080"
        sess.timeout = 10
        sess.connect_timeout = 10
        response = sess.get("/")
        expect(response.body).to eq("any")
      end
    end
  end
end
