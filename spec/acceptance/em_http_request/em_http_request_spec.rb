require 'spec_helper'
require 'acceptance/webmock_shared'
require 'ostruct'
require 'tempfile'

unless RUBY_PLATFORM =~ /java/
  require 'acceptance/em_http_request/em_http_request_spec_helper'

  describe "EM::HttpRequest" do
    include EMHttpRequestSpecHelper

    include_context "with WebMock", :no_status_message

    it "loads a YAML or Marshal dump of a client" do
      require 'yaml'
      client = EventMachine::HttpClient.new(nil, nil)
      # Psych 4 loads only plain data with YAML.load
      load_yaml = YAML.respond_to?(:unsafe_load) ? :unsafe_load : :load
      jar_class = WebMock::HttpLibAdapters::EmHttpRequestAdapter::OriginalHttpClient::CookieJar

      [YAML.public_send(load_yaml, client.to_yaml), Marshal.load(Marshal.dump(client))].each do |loaded|
        expect(loaded.instance_variable_get(:@cookiejar)).to be_a(jar_class)
      end
    end

    #functionality only supported for em-http-request 1.x
    if defined?(EventMachine::HttpConnection)
      context 'when a real request is made and redirects are followed', net_connect: true do
        before { WebMock.allow_net_connect! }

        # This url redirects to the https URL.
        let(:http_url) { "http://raw.github.com:80/gist/fb555cb593f3349d53af/6921dd638337d3f6a51b0e02e7f30e3c414f70d6/vcr_gist" }
        let(:https_url) { http_url.gsub('http', 'https').gsub('80', '443') }

        def make_request
          EM.run do
            request = EM::HttpRequest.new(http_url, ssl: {verify_peer: false}).get(redirects: 1)
            request.callback { EM.stop }
          end
        end

        it "invokes the globally_stub_request hook with both requests" do
          urls = []
          WebMock.globally_stub_request { |r| urls << r.uri.to_s; nil }

          make_request

          expect(urls).to eq([http_url, https_url])
        end

        it 'invokes the after_request hook with both requests' do
          urls = []
          WebMock.after_request { |req, res| urls << req.uri.to_s }

          make_request

          expect(urls).to eq([http_url, https_url])
        end
      end

      describe "recording redirects" do
        include LocalHTTPServer

        after { WebMock.disable_net_connect! }

        it "records empty headers when the next connection closes before sending a response" do
          responses = []
          WebMock.after_request { |_request, response| responses << response }
          capture_requests(response: "") do |destination|
            location = "http://127.0.0.1:#{destination}/next"
            redirect = "HTTP/1.1 302 Found\r\nLocation: #{location}\r\nX_First: yes\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
            capture_requests(response: redirect) do |origin|
              EM.run do
                request = EM::HttpRequest.new("http://127.0.0.1:#{origin}/").get(redirects: 1)
                request.callback { EM.stop }
                request.errback { EM.stop }
              end
            end
          end
          expect(responses.map { |r| r.status.first }).to eq([302, 0])
          expect(responses.first.headers).to include("X_First" => "yes")
          expect(responses.last.headers).to eq({})
        ensure
          WebMock.reset_callbacks
        end

        it "updates Host and Cookie headers on real cross-host redirects" do
          destination_port = nil
          destination_requests = capture_requests(response: "HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: close\r\n\r\nok") do |destination|
            destination_port = destination
            location = "http://127.0.0.1:#{destination}/next"
            redirect = "HTTP/1.1 302 Found\r\nLocation: #{location}\r\nSet-Cookie: sid=abc\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
            capture_requests(response: redirect) do |origin|
              EM.run do
                request = EM::HttpRequest.new("http://127.0.0.1:#{origin}/start").get(redirects: 1)
                request.callback { EM.stop }
                request.errback { EM.stop }
              end
            end
          end

          head = destination_requests.first.first
          expect(head).to match(/^Host: 127\.0\.0\.1:#{destination_port}\r\n/i)
          expect(head).to match(/^Cookie: sid=abc\r\n/i)
          expect(WebMock).to have_requested(:get, "http://127.0.0.1:#{destination_port}/next").
            with(headers: {"Host" => "127.0.0.1:#{destination_port}", "Cookie" => "sid=abc"})
        end

        # em-http-request 1.0.x calls redirect(client) after setting the new URI.
        it "follows a real redirect when em-http-request passes only the client" do
          original = WebMock::HttpLibAdapters::EmHttpRequestAdapter::OriginalHttpConnection
          original_redirect = original.instance_method(:redirect)
          original.send(:define_method, :redirect) { |client| @pending.push(client) }

          response = nil
          destination_requests = capture_requests(response: "HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: close\r\n\r\nok") do |destination|
            redirect = "HTTP/1.1 302 Found\r\nLocation: http://127.0.0.1:#{destination}/next\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
            capture_requests(response: redirect) do |origin|
              EM.run do
                connection = EM::HttpRequest.new("http://127.0.0.1:#{origin}/start")
                connection.define_singleton_method(:redirect) do |client, *location|
                  client.req.set_uri(*location) if location.any?
                  super(client)
                end
                request = connection.get(redirects: 1)
                request.callback { response = request.response; EM.stop }
                request.errback { response = request.error; EM.stop }
              end
            end
          end

          expect(response).to eq("ok")
          expect(destination_requests.first.first).to start_with("GET /next HTTP/1.1\r\n")
        ensure
          original.send(:define_method, :redirect, original_redirect)
        end
      end

      describe "following stubbed redirects" do
        include LocalHTTPServer

        before { WebMock.disable_net_connect! }
        after { WebMock.disable_net_connect! }

        def perform(uri, method: :get, **options)
          events = []
          client = nil
          EM.run do
            http = EM::HttpRequest.new(uri).public_send(method, options)
            http.headers { |h| events << [:headers, h.status] }
            http.callback { |c| client = c; events << [:callback, c.response_header.status, c.response]; EM.stop }
            http.errback { |c| client = c; events << [:errback, c.error]; EM.stop }
          end
          [client, events]
        end

        def with_single_request_server(response)
          server = TCPServer.new("127.0.0.1", 0)
          thread = Thread.new do
            client = server.accept
            begin
              head = +""
              while (line = client.gets) && line != "\r\n"
                head << line
              end
              client.write(response)
              head
            ensure
              client.close
            end
          end
          thread.report_on_exception = false
          yield server.addr[1], thread
        ensure
          thread&.kill
          server&.close
        end

        it "follows a stubbed redirect when redirects option is given" do
          stub_request(:get, "http://www.example.com/old").
            to_return(status: 302, headers: {"Location" => "http://www.example.com/new"}, body: "old")
          stub_request(:get, "http://www.example.com/new").
            to_return(status: 200, body: "new")

          after_urls = []
          WebMock.after_request { |req, _res| after_urls << req.uri.to_s }

          client, events = perform("http://www.example.com/old", redirects: 1)

          expect(events).to eq([[:headers, 302], [:headers, 200], [:callback, 200, "new"]])
          expect(client.response_header.status).to eq(200)
          expect(client.response).to eq("new")
          expect(client.last_effective_url).to eq(Addressable::URI.parse("http://www.example.com/new"))
          expect(client.redirects).to eq(1)
          expect(WebMock).to have_requested(:get, "http://www.example.com/old").once
          expect(WebMock).to have_requested(:get, "http://www.example.com/new").once
          expect(after_urls).to eq(["http://www.example.com:80/old", "http://www.example.com:80/new"])
        ensure
          WebMock.reset_callbacks
        end

        it "does not follow a stubbed redirect when redirects is not given or zero" do
          stub_request(:get, "http://www.example.com/old").
            to_return(status: 302, headers: {"Location" => "http://www.example.com/new"}, body: "old")
          stub_request(:get, "http://www.example.com/new").
            to_return(status: 200, body: "new")

          client, events = perform("http://www.example.com/old")

          expect(events).to eq([[:headers, 302], [:callback, 302, "old"]])
          expect(client.last_effective_url).to eq(Addressable::URI.parse("http://www.example.com/old"))
          expect(client.redirects).to eq(0)
          expect(WebMock).not_to have_requested(:get, "http://www.example.com/new")
        end

        it "follows multiple stubbed redirects and stops at the redirect limit" do
          stub_request(:get, "http://www.example.com/a").
            to_return(status: 302, headers: {"Location" => "/b"}, body: "a")
          stub_request(:get, "http://www.example.com/b").
            to_return(status: 302, headers: {"Location" => "/c"}, body: "b")
          stub_request(:get, "http://www.example.com/c").
            to_return(status: 200, body: "c")

          client, events = perform("http://www.example.com/a", redirects: 2)
          expect(events).to eq([[:headers, 302], [:headers, 302], [:headers, 200], [:callback, 200, "c"]])
          expect(client.last_effective_url).to eq(Addressable::URI.parse("http://www.example.com/c"))
          expect(client.redirects).to eq(2)

          WebMock.reset_executed_requests!

          limited, limited_events = perform("http://www.example.com/a", redirects: 1)
          expect(limited_events).to eq([[:headers, 302], [:headers, 302], [:callback, 302, "b"]])
          expect(limited.last_effective_url).to eq(Addressable::URI.parse("http://www.example.com/b"))
          expect(limited.redirects).to eq(1)
          expect(WebMock).not_to have_requested(:get, "http://www.example.com/c")
        end

        it "resolves relative locations, fragments, and uppercase schemes" do
          stub_request(:get, "http://www.example.com/dir/start").
            to_return(status: 302, headers: {"Location" => "sibling"})
          stub_request(:get, "http://www.example.com/dir/sibling").
            to_return(status: 302, headers: {"Location" => "HTTP://other.example.com/docs#install"})
          stub_request(:get, "http://other.example.com/docs").
            with(headers: {"Host" => "other.example.com"}).
            to_return(status: 200, body: "docs")

          client, _events = perform("http://www.example.com/dir/start", redirects: 2)

          expect(client.response_header.status).to eq(200)
          expect(client.response).to eq("docs")
          expect(client.last_effective_url.to_s).to eq("HTTP://other.example.com/docs#install")
        end

        it "forwards cookies, updates Host, and replaces initial query params on redirect" do
          stub_request(:get, "http://first.example.com/old?x=1").
            to_return(status: 302, headers: {
              "Location" => "http://second.example.com/new?y=2",
              "Set-Cookie" => "sid=abc; domain=.example.com; path=/"
            })
          stub_request(:get, "http://second.example.com/new?y=2").
            with(headers: {"Host" => "second.example.com", "Cookie" => "sid=abc"}).
            to_return(status: 200, body: "with-cookie")

          client, _events = perform("http://first.example.com/old", query: {x: 1}, redirects: 1)
          expect(client.response).to eq("with-cookie")

          stub_request(:get, "http://second.example.com/new?y=2").
            with(headers: hash_excluding("Cookie")).
            to_return(status: 200, body: "without-cookie")

          client_no_cookies, _events = perform("http://first.example.com/old", query: {x: 1}, redirects: 1, pass_cookies: false)
          expect(client_no_cookies.response).to eq("without-cookie")
        end

        it "follows a stubbed HEAD redirect" do
          stub_request(:head, "http://www.example.com/old").
            to_return(status: 302, headers: {"Location" => "/new", "Content-Length" => "3"})
          stub_request(:head, "http://www.example.com/new").
            to_return(status: 200, headers: {"Content-Length" => "5"})

          client, events = perform("http://www.example.com/old", method: :head, redirects: 1)

          expect(events).to eq([[:headers, 302], [:headers, 200], [:callback, 200, ""]])
          expect(client.response_header["CONTENT_LENGTH"]).to eq("5")
          expect(client.redirects).to eq(1)
        end

        it "follows a stubbed POST redirect preserving method and body" do
          stub_request(:post, "http://www.example.com/old").with(body: "hello").
            to_return(status: 302, headers: {"Location" => "/new"})
          stub_request(:post, "http://www.example.com/new").with(body: "hello").
            to_return(status: 200, body: "posted")

          client, _events = perform("http://www.example.com/old", method: :post, body: "hello", redirects: 1)
          expect(client.response).to eq("posted")
        end

        it "streams response chunks across a stubbed redirect" do
          stub_request(:get, "http://www.example.com/old").
            to_return(status: 302, headers: {"Location" => "/new"}, body: "old")
          stub_request(:get, "http://www.example.com/new").
            to_return(status: 200, body: "new")

          chunks = []
          final_status = nil
          EM.run do
            http = EM::HttpRequest.new("http://www.example.com/old").get(redirects: 1)
            http.stream { |chunk| chunks << chunk }
            http.callback { |c| final_status = c.response_header.status; EM.stop }
          end

          expect(chunks).to eq(["old", "new"])
          expect(final_status).to eq(200)
        end

        it "runs request middleware per hop and lets response middleware stop a redirect" do
          stub_request(:get, "http://www.example.com/old").
            to_return(status: 302, headers: {"Location" => "/new"}, body: "old")
          stub_request(:get, "http://www.example.com/new").
            to_return(status: 200, body: "new")

          seen_uris = []
          req_middleware = Class.new do
            define_method(:request) do |client, head, body|
              seen_uris << client.req.uri.to_s
              [head, body]
            end
          end

          EM.run do
            conn = EM::HttpRequest.new("http://www.example.com/old")
            conn.use req_middleware
            http = conn.get(redirects: 1)
            http.callback { EM.stop }
          end
          expect(seen_uris).to eq(["http://www.example.com/old", "http://www.example.com/new"])

          stop_middleware = Class.new do
            def response(resp)
              resp.req.redirects = 0
            end
          end

          WebMock.reset_executed_requests!
          stopped = nil
          EM.run do
            conn = EM::HttpRequest.new("http://www.example.com/old")
            conn.use stop_middleware
            http = conn.get(redirects: 1)
            http.callback { |c| stopped = c; EM.stop }
          end
          expect(stopped.response_header.status).to eq(302)
          expect(WebMock).not_to have_requested(:get, "http://www.example.com/new")
        end

        it "raises NetConnectNotAllowedError when a stubbed redirect target is not stubbed" do
          stub_request(:get, "http://www.example.com/old").
            to_return(status: 302, headers: {"Location" => "http://www.example.com/unstubbed"})

          expect {
            perform("http://www.example.com/old", redirects: 1)
          }.to raise_error(WebMock::NetConnectNotAllowedError, %r{GET http://www\.example\.com/unstubbed})
        end

        it "raises NetConnectNotAllowedError when a real redirect target is blocked" do
          WebMock.disable_net_connect!(allow: "127.0.0.1")
          redirect = "HTTP/1.1 302 Found\r\nLocation: http://blocked.example.test/next\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"

          with_single_request_server(redirect) do |port, _thread|
            expect {
              perform("http://127.0.0.1:#{port}/start", redirects: 1)
            }.to raise_error(WebMock::NetConnectNotAllowedError, %r{GET http://blocked\.example\.test/next})
          end
        end

        it "follows a stubbed redirect to an allowed real server" do
          WebMock.disable_net_connect!(allow_localhost: true)
          response = "HTTP/1.1 200 OK\r\nContent-Length: 4\r\nConnection: close\r\n\r\nreal"

          with_single_request_server(response) do |port, thread|
            stub_request(:get, "https://stubbed.example.test/old").
              to_return(status: 302, headers: {"Location" => "http://127.0.0.1:#{port}/real"})

            client, events = perform("https://stubbed.example.test/old", redirects: 1)

            expect(events).to eq([[:headers, 302], [:headers, 200], [:callback, 200, "real"]])
            expect(client.last_effective_url).to eq(Addressable::URI.parse("http://127.0.0.1:#{port}/real"))
            expect(thread.value).to include("GET /real HTTP/1.1")
          end
        end

        [false, true].each do |keepalive|
          it "sends a request redirected from a stub only to the destination server with keepalive: #{keepalive}" do
            response = "HTTP/1.1 200 OK\r\nContent-Length: 4\r\nConnection: close\r\n\r\nreal"

            with_single_request_server(response) do |origin, origin_thread|
              with_single_request_server(response) do |destination, destination_thread|
                WebMock.disable_net_connect!(allow: "127.0.0.1:#{destination}")
                stub_request(:get, "http://127.0.0.1:#{origin}/old").
                  to_return(status: 302, headers: {"Location" => "http://127.0.0.1:#{destination}/new"}, body: "")

                client, events = perform("http://127.0.0.1:#{origin}/old", redirects: 1, keepalive: keepalive)

                expect(events).to eq([[:headers, 302], [:headers, 200], [:callback, 200, "real"]])
                expect(client.last_effective_url).to eq(Addressable::URI.parse("http://127.0.0.1:#{destination}/new"))
                expect(origin_thread.join(0.1)).to be_nil, "the stubbed origin received a request"
                expect(destination_thread.join(5)&.value).to start_with("GET /new HTTP/1.1\r\n")
                expect(WebMock).to have_requested(:get, "http://127.0.0.1:#{destination}/new").once
              end
            end
          end
        end

        it "follows a real redirect to a stubbed destination without connecting to the destination" do
          stub_request(:get, "http://stubbed.example.test/final").
            to_return(status: 200, body: "stubbed-final")
          redirect = "HTTP/1.1 302 Found\r\nLocation: http://stubbed.example.test/final\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"

          client = nil
          events = nil
          capture_requests(response: redirect) do |origin|
            client, events = perform("http://127.0.0.1:#{origin}/start", redirects: 1)
          end

          expect(events).to eq([[:headers, 302], [:headers, 200], [:callback, 200, "stubbed-final"]])
          expect(client.last_effective_url).to eq(Addressable::URI.parse("http://stubbed.example.test/final"))
          expect(WebMock).to have_requested(:get, "http://stubbed.example.test/final").once
        end

        it "fails with errback when a stubbed redirect has an invalid Location header" do
          stub_request(:get, "http://www.example.com/old").
            to_return(status: 302, headers: {"Location" => "http://"}, body: "old")

          client, events = perform("http://www.example.com/old", redirects: 1)

          expect(events).to eq([[:headers, 302], [:errback, "Location header format error"]])
          callback_called = false
          client.callback { callback_called = true }
          expect(callback_called).to eq(false)
        end

        it "fails with errback when the redirected stubbed request times out" do
          stub_request(:get, "http://www.example.com/old").
            to_return(status: 302, headers: {"Location" => "http://www.example.com/slow"})
          stub_request(:get, "http://www.example.com/slow").to_timeout

          client, events = perform("http://www.example.com/old", redirects: 1)

          expect(events).to eq([[:headers, 302], [:errback, Errno::ETIMEDOUT]])
          expect(client.error).to eq(Errno::ETIMEDOUT)
        end

        context "with keepalive enabled" do
          it "follows a same-origin stubbed redirect" do
            stub_request(:get, "http://www.example.com/old").
              to_return(status: 302, headers: {"Location" => "/new"}, body: "")
            stub_request(:get, "http://www.example.com/new").
              to_return(status: 200, body: "new")

            client, events = perform("http://www.example.com/old", redirects: 1, keepalive: true)

            expect(events).to eq([[:headers, 302], [:headers, 200], [:callback, 200, "new"]])
            expect(client.last_effective_url).to eq(Addressable::URI.parse("http://www.example.com/new"))
          end

          it "follows a cross-origin stubbed redirect" do
            stub_request(:get, "http://first.example.com/old").
              to_return(status: 302, headers: {"Location" => "http://second.example.com/new"}, body: "")
            stub_request(:get, "http://second.example.com/new").
              with(headers: {"Host" => "second.example.com"}).
              to_return(status: 200, body: "other")

            client, events = perform("http://first.example.com/old", redirects: 1, keepalive: true)

            expect(events).to eq([[:headers, 302], [:headers, 200], [:callback, 200, "other"]])
            expect(client.last_effective_url).to eq(Addressable::URI.parse("http://second.example.com/new"))
          end

          it "raises NetConnectNotAllowedError on unstubbed same-origin and cross-origin redirects" do
            stub_request(:get, "http://first.example.com/same").
              to_return(status: 302, headers: {"Location" => "/unstubbed"})
            stub_request(:get, "http://first.example.com/cross").
              to_return(status: 302, headers: {"Location" => "http://second.example.com/unstubbed"})

            expect {
              perform("http://first.example.com/same", redirects: 1, keepalive: true)
            }.to raise_error(WebMock::NetConnectNotAllowedError, %r{GET http://first\.example\.com/unstubbed})

            expect {
              perform("http://first.example.com/cross", redirects: 1, keepalive: true)
            }.to raise_error(WebMock::NetConnectNotAllowedError, %r{GET http://second\.example\.com/unstubbed})
          end

          it "follows a same-origin stubbed redirect to an allowed real server" do
            WebMock.disable_net_connect!(allow_localhost: true)
            response = "HTTP/1.1 200 OK\r\nContent-Length: 4\r\nConnection: close\r\n\r\nreal"

            with_single_request_server(response) do |port, _thread|
              stub_request(:get, "http://127.0.0.1:#{port}/old").
                to_return(status: 302, headers: {"Location" => "/real"}, body: "")

              client, events = perform("http://127.0.0.1:#{port}/old", redirects: 1, keepalive: true)

              expect(events).to eq([[:headers, 302], [:headers, 200], [:callback, 200, "real"]])
              expect(client.last_effective_url).to eq(Addressable::URI.parse("http://127.0.0.1:#{port}/real"))
            end
          end
        end
      end

      describe "with middleware" do

        it "should work with request middleware" do
          stub_request(:get, "www.example.com").with(body: 'bar')

          middleware = Class.new do
            def request(client, head, body)
              [{}, 'bar']
            end
          end

          EM.run do
            conn = EventMachine::HttpRequest.new('http://www.example.com/')

            conn.use middleware

            http = conn.get(body: 'foo')

            http.callback do
              expect(WebMock).to have_requested(:get, "www.example.com").with(body: 'bar')
              EM.stop
            end
          end
        end

        it "only calls request middleware once" do
          stub_request(:get, "www.example.com")

          middleware = Class.new do
            def self.called!
              @called = called + 1
            end

            def self.called
              @called || 0
            end

            def request(client, head, body)
              self.class.called!
              [head, body]
            end
          end

          EM.run do
            conn = EventMachine::HttpRequest.new('http://www.example.com/')
            conn.use middleware
            http = conn.get
            http.callback do
              expect(middleware.called).to eq(1)
              EM.stop
            end
          end
        end

        let(:response_middleware) do
          Class.new do
            def response(resp)
              resp.response = 'bar'
            end
          end
        end

        it "should work with response middleware" do
          stub_request(:get, "www.example.com").to_return(body: 'foo')

          EM.run do
            conn = EventMachine::HttpRequest.new('http://www.example.com/')

            conn.use response_middleware

            http = conn.get

            http.callback do
              expect(http.response).to eq('bar')
              EM.stop
            end
          end
        end

        let(:webmock_server_url) { "http://#{WebMockServer.instance.host_with_port}/" }

        shared_examples_for "em-http-request middleware/after_request hook integration" do
          it 'yields the original raw body to the after_request hook even if a response middleware modifies the body' do
            yielded_response_body = nil
            ::WebMock.after_request do |request, response|
              yielded_response_body = response.body
            end

            EM::HttpRequest.use response_middleware

            EM.run do
              http = EventMachine::HttpRequest.new(webmock_server_url).get
              http.callback { EM.stop }
            end

            expect(yielded_response_body).to eq("hello world")
          end
        end

        context 'making a real request', net_connect: true do
          before { WebMock.allow_net_connect! }
          include_examples "em-http-request middleware/after_request hook integration"

          it "doesn't modify headers" do
            EM.run do
              conn = EventMachine::HttpRequest.new(webmock_server_url)
              http = conn.post(head: { 'content-length' => '4' }, body: 'test')
              expect(conn).to receive(:send_data).with(/POST \/ HTTP\/1.1\r\nContent-Length: 4\r\nConnection: close\r\nHost: localhost:\d+\r\nUser-Agent: EventMachine HttpClient\r\nAccept-Encoding: gzip, compressed\r\n\r\n/).and_call_original
              expect(conn).to receive(:send_data).with('test')
              http.callback do
                EM.stop
              end
            end
          end

          it "only calls request middleware once" do
            middleware = Class.new do
              def self.called!
                @called = called + 1
              end

              def self.called
                @called || 0
              end

              def request(client, head, body)
                self.class.called!
                [head, body]
              end
            end

            EM.run do
              conn = EventMachine::HttpRequest.new(webmock_server_url)
              conn.use middleware
              http = conn.get
              http.callback do
                expect(middleware.called).to eq(1)
                EM.stop
              end
            end
          end
        end

        context 'when the request is stubbed' do
          before { stub_request(:get, webmock_server_url).to_return(body: 'hello world') }
          include_examples "em-http-request middleware/after_request hook integration"
        end
      end

      it 'should trigger error callbacks asynchronously' do
        stub_request(:get, 'www.example.com').to_timeout
        called = false

        EM.run do
          conn = EventMachine::HttpRequest.new('http://www.example.com/')
          http = conn.get
          http.errback do
            called = true
            EM.stop
          end
          expect(called).to eq(false)
        end

        expect(called).to eq(true)
      end

      # not pretty, but it works
      if defined?(EventMachine::Synchrony)
        describe "with synchrony" do
          let(:webmock_em_http) { File.expand_path(File.join(File.dirname(__FILE__), "../lib/webmock/http_lib_adapters/em_http_request/em_http_request_1_x.rb")) }

          before(:each) do
            # need to reload the webmock em-http adapter after we require synchrony
            WebMock::HttpLibAdapters::EmHttpRequestAdapter.disable!
            $".delete webmock_em_http
            $".delete File.expand_path(File.join(File.dirname(__FILE__), "../../../lib/webmock/http_lib_adapters/em_http_request_adapter.rb"))
            require 'em-synchrony'
            require 'em-synchrony/em-http'
            require File.expand_path(File.join(File.dirname(__FILE__), "../../../lib/webmock/http_lib_adapters/em_http_request_adapter.rb"))
          end

          it "should work" do
            stub_request(:post, /.*.testserver.com*/).to_return(body: 'ok')
            expect {
              EM.run do
                fiber = Fiber.new do
                  EM::HttpRequest.new("http://www.testserver.com").post body: "foo=bar&baz=bang", timeout: 60
                  EM.stop
                end
                fiber.resume
              end
            }.not_to raise_error
          end

          after(:each) do
            EM.send(:remove_const, :Synchrony)
            EM.send(:remove_const, :HTTPMethods)
            WebMock::HttpLibAdapters::EmHttpRequestAdapter.disable!
            $".reject! {|path| path.include? "em-http-request"}
            $".delete webmock_em_http
            $".delete File.expand_path(File.join(File.dirname(__FILE__), "../../../lib/webmock/http_lib_adapters/em_http_request_adapter.rb"))
            require 'em-http-request'
            require File.expand_path(File.join(File.dirname(__FILE__), "../../../lib/webmock/http_lib_adapters/em_http_request_adapter.rb"))
          end
        end
      end
    end

    it "should work with streaming" do
      stub_request(:get, "www.example.com").to_return(body: "abc")
      response = ""
      EM.run {
        http = EventMachine::HttpRequest.new('http://www.example.com/').get
        http.stream { |chunk| response = chunk; EM.stop  }
      }
      expect(response).to eq("abc")
    end

    it "should work with responses that use chunked transfer encoding" do
      stub_request(:get, "www.example.com").to_return(body: "abc", headers: { 'Transfer-Encoding' => 'chunked' })
      expect(http_request(:get, "http://www.example.com").body).to eq("abc")
    end

    it "should work with optional query params" do
      stub_request(:get, "www.example.com/?x=3&a[]=b&a[]=c").to_return(body: "abc")
      expect(http_request(:get, "http://www.example.com/?x=3", query: {"a" => ["b", "c"]}).body).to eq("abc")
    end

    it "should work with optional query params declared as string" do
      stub_request(:get, "www.example.com/?x=3&a[]=b&a[]=c").to_return(body: "abc")
      expect(http_request(:get, "http://www.example.com/?x=3", query: "a[]=b&a[]=c").body).to eq("abc")
    end

    it "should work when the body is passed as a Hash" do
      stub_request(:post, "www.example.com").with(body: {a: "1", b: "2"}).to_return(body: "ok")
      expect(http_request(:post, "http://www.example.com", body: {a: "1", b: "2"}).body).to eq("ok")
    end

    if defined?(EventMachine::HttpConnection)
      it "records an open file body as bytes and leaves its position available for sending" do
        url = "http://www.example.com/"
        File.open(__FILE__, "rb") do |file|
          file.read(5)
          expected = File.binread(__FILE__, 10, 5)
          stub = stub_request(:post, url).with { |req| req.body.equal?(file) }
          http_request(:post, url, body: file, headers: {"Content-Length" => "10"})
          expect(stub).to have_been_requested.once.with(body: expected)
          expect(file.read(10)).to eq(expected)
          expect(executed_requests.last.body).to eq(expected)
        end
      end

      it "leaves a buffered file wrapper's transformation to the upload reader" do
        reader_class = Class.new(SimpleDelegator) do
          def read(*args)
            data = super
            data.tr!("A-Za-z", "N-ZA-Mn-za-m") if data
            data
          end
        end
        url = "http://www.example.com/"
        stub_request(:post, url).to_return { |req| {body: req.body.read} }
        Tempfile.create("upload") do |file|
          file.write("header\nhello")
          file.rewind
          file.gets
          reader = reader_class.new(file)
          expect(http_request(:post, url, body: reader).body).to eq("uryyb")
          expect(executed_requests.last.body).to eq(reader.to_s)
        end
      end

      it "verifies live matches separately when different uploads have the same recorded bytes" do
        url = "http://www.example.com/"
        fallback = stub_request(:post, url)
        stream_stub = stub_request(:post, url).with { |req| req.body.is_a?(StringIO) }
        string_stub = stub_request(:post, url).with { |req| req.body == "data" }

        http_request(:post, url, body: StringIO.new("data"))
        http_request(:post, url, body: "data")
        expect(string_stub).to have_been_requested.once
        expect(stream_stub).to have_been_requested.once.with(body: "data")
        expect(stream_stub).not_to have_been_requested.with(body: "other")
        expect(fallback).to have_been_requested.twice
        expect(a_request(:post, url).with(body: "data")).to have_been_made.twice

        stream_stub.with { |req| req.body == "other" }
        expect(stream_stub).not_to have_been_requested
        WebMock.reset_executed_requests!
        expect(string_stub).not_to have_been_requested
      end

      it "keeps matches from before a reset out of subsequent upload counts" do
        url = "http://www.example.com/"
        first = true
        stub_request(:post, url)
        stub = stub_request(:post, url).with do |_req|
          if first
            first = false
            WebMock.reset_executed_requests!
            true
          else
            false
          end
        end
        2.times { http_request(:post, url, body: StringIO.new("same bytes")) }
        expect(stub).not_to have_been_requested
        expect(executed_requests.map(&:body)).to eq(["same bytes"])
      end

      it "records the outer request before its response reads the stream and makes another request" do
        stub_request(:get, "example.com/inner")
        stub_request(:post, "example.com/upload").to_return do |req|
          Net::HTTP.get(URI("http://example.com/inner"))
          {body: req.body.read}
        end
        response = http_request(:post, "http://example.com/upload", body: StringIO.new("payload"))
        expect(response.body).to eq("payload")
        expect(executed_requests.map { |req| [req.uri.path, req.body] }).to eq([["/upload", "payload"], ["/inner", nil]])
      end

      it "should work when a file is passed as body" do
        stub_request(:post, "www.example.com").with(body: File.read(__FILE__)).to_return(body: "ok")
        expect(http_request(:post, "http://www.example.com", file: __FILE__).body).to eq("ok")
      end
    end

    it "should work with UTF-8 strings" do
      body = "Привет, Мир!"
      stub_request(:post, "www.example.com").to_return(body: body)
      expect(http_request(:post, "http://www.example.com").body.bytesize).to eq(body.bytesize)
    end

    it "should work with multiple requests to the same connection" do
      stub_request(:get, "www.example.com/foo").to_return(body: "bar")
      stub_request(:get, "www.example.com/baz").to_return(body: "wombat")
      err1  = nil
      err2  = nil
      body1 = nil
      body2 = nil
      i = 0

      EM.run do
        conn = EM::HttpRequest.new("http://www.example.com")
        conn.get(path: "/foo").callback do |resp|
          body1 = resp.response
          i += 1; EM.stop if i == 2
        end.errback do |resp|
          err1  = resp.error
          i += 1; EM.stop if i == 2
        end

        conn.get(path: "/baz").callback do |resp|
          body2 = resp.response
          i += 1; EM.stop if i == 2
        end.errback do |resp|
          err2  = resp.error
          i += 1; EM.stop if i == 2
        end
      end

      expect(err1).to be(nil)
      expect(err2).to be(nil)
      expect(body1).to eq("bar")
      expect(body2).to eq("wombat")
    end

    it "should work with multiple requests to the same connection when the first request times out" do
      stub_request(:get, "www.example.com/foo").to_timeout.then.to_return(body: "wombat")
      err  = nil
      body = nil

      EM.run do
        conn = EM::HttpRequest.new("http://www.example.com")
        conn.get(path: "/foo").callback do |resp|
          err = :success_from_timeout
          EM.stop
        end.errback do |resp|
          conn.get(path: "/foo").callback do |retry_resp|
            expect(retry_resp.response_header.status).to eq(200)
            body = retry_resp.response
            EM.stop
          end.errback do |retry_resp|
            err = retry_resp.error
            EM.stop
          end
        end
      end

      expect(err).to be(nil)
      expect(body).to eq("wombat")
    end

    describe "mocking EM::HttpClient API" do
      let(:uri) { "http://www.example.com/" }

      before do
        stub_request(:get, uri)
        WebMock::HttpLibAdapters::EmHttpRequestAdapter.enable!
      end

      def client(uri, options = {})
        client = nil
        EM.run do
          client = EventMachine::HttpRequest.new(uri).get(options)
          client.callback { EM.stop }
          client.errback { failed }
        end
        client
      end

      subject { client(uri) }

      it 'should support #uri' do
        expect(subject.uri).to eq(Addressable::URI.parse(uri))
      end

      it 'should support #last_effective_url' do
        expect(subject.last_effective_url).to eq(Addressable::URI.parse(uri))
      end

      context "with a query" do
        let(:uri) { "http://www.example.com/?a=1&b=2" }
        subject { client("http://www.example.com/?a=1", query: { 'b' => 2 }) }

        it "#request_signature doesn't mutate the original uri" do
          expect(subject.uri).to eq(Addressable::URI.parse("http://www.example.com/?a=1"))
          signature = WebMock::RequestRegistry.instance.requested_signatures.hash.keys.first
          expect(signature.uri).to eq(Addressable::URI.parse(uri))
        end
      end

      describe 'get_response_cookie' do

        before(:each) do
          stub_request(:get, "http://example.org/").
          to_return(headers: { 'Set-Cookie' => cookie_string })
        end

        describe 'success' do

          context 'with only one cookie' do

            let(:cookie_name) { 'name_of_the_cookie' }
            let(:cookie_value) { 'value_of_the_cookie' }
            let(:cookie_string) { "#{cookie_name}=#{cookie_value}" }

            it 'successfully gets the cookie' do
              EM.run {
                http = EventMachine::HttpRequest.new('http://example.org').get

                http.errback { fail(http.error) }
                http.callback {
                  expect(http.get_response_cookie(cookie_name)).to eq(cookie_value)
                  EM.stop
                }
              }
            end
          end

          context 'with several cookies' do

            let(:cookie_name) { 'name_of_the_cookie' }
            let(:cookie_value) { 'value_of_the_cookie' }
            let(:cookie_2_name) { 'name_of_the_2nd_cookie' }
            let(:cookie_2_value) { 'value_of_the_2nd_cookie' }
            let(:cookie_string) { %W(#{cookie_name}=#{cookie_value} #{cookie_2_name}=#{cookie_2_value}) }

            it 'successfully gets both cookies' do
              EM.run {
                http = EventMachine::HttpRequest.new('http://example.org').get

                http.errback { fail(http.error) }
                http.callback {
                  expect(http.get_response_cookie(cookie_name)).to eq(cookie_value)
                  expect(http.get_response_cookie(cookie_2_name)).to eq(cookie_2_value)
                  EM.stop
                }
              }
            end
          end
        end

        describe 'failure' do

          let(:cookie_string) { 'a=b' }

          it 'returns nil when no cookie is found' do
            EM.run {
                http = EventMachine::HttpRequest.new('http://example.org').get

                http.errback { fail(http.error) }
                http.callback {
                  expect(http.get_response_cookie('not_found_cookie')).to eq(nil)
                  EM.stop
                }
              }
          end
        end
      end
    end

  end
end
