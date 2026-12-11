shared_context "allowing and disabling net connect" do |*adapter_info|
  describe "when net connect" do
    describe "is allowed", net_connect: true do
      before(:each) do
        WebMock.allow_net_connect!
      end

      it "should make a real web request if request is not stubbed" do
        expect(http_request(:get, webmock_server_url).status).to eq("200")
      end

      it "should make a real https request if request is not stubbed" do
        unless http_library == :httpclient
          result = http_request(:get, "https://www.google.com/").body
          if result.respond_to? :encode
            result = result.encode(
              'UTF-8',
              'binary',
              invalid: :replace,
              undef: :replace,
              replace: ''
            )
          end
          expect(result).to match(/.*google.*/)
        end
      end

      it "should return stubbed response if request was stubbed" do
        stub_request(:get, "www.example.com").to_return(body: "abc")
        expect(http_request(:get, "http://www.example.com/").body).to eq("abc")
      end
    end

    describe "with the Selenium exception" do
      let(:selenium_headers) { {"User-Agent" => "selenium/4.55.0 (macOS, arm64)"} }

      it "allows Selenium and blocks an ordinary request to the same URL" do
        WebMock.disable_net_connect!(allow: :selenium)
        expect(http_request(:get, webmock_server_url, headers: selenium_headers).status).to eq("200")
        expect { http_request(:get, webmock_server_url, headers: {"User-Agent" => "Ruby"}) }.
          to raise_error(WebMock::NetConnectNotAllowedError)
      end

      it "serves a matching stub even when a real Selenium request is allowed" do
        WebMock.disable_net_connect!(allow: :selenium)
        stub_request(:get, webmock_server_url).to_return(body: "stubbed")
        expect(http_request(:get, webmock_server_url, headers: selenium_headers).body).to eq("stubbed")
      end
    end

    describe "is allowed with disallow" do
      it "blocks an unstubbed request to a listed host and still serves a matching stub" do
        WebMock.allow_net_connect!(disallow: WebMockServer.instance.host_with_port)
        expect { http_request(:get, webmock_server_url) }.to raise_error(
          WebMock::NetConnectNotAllowedError, /Real HTTP connections to this destination are disabled/)
        stub_request(:get, webmock_server_url).to_return(body: "stubbed")
        expect(http_request(:get, webmock_server_url).body).to eq("stubbed")
      end

      it "allows a real request to an unlisted host" do
        WebMock.allow_net_connect!(disallow: "billing.example")
        expect(http_request(:get, webmock_server_url).status).to eq("200")
      end
    end

    describe "is not allowed" do
      before(:each) do
        WebMock.disable_net_connect!
      end

      it "should return stubbed response if request was stubbed" do
        stub_request(:get, "www.example.com").to_return(body: "abc")
        expect(http_request(:get, "http://www.example.com/").body).to eq("abc")
      end

      it "should return stubbed response if request with path was stubbed" do
        stub_request(:get, "www.example.com/hello_world").to_return(body: "abc")
        expect(http_request(:get, "http://www.example.com/hello_world").body).to eq("abc")
      end

      it "should raise exception if request was not stubbed" do
        expect {
          http_request(:get, "http://www.example.com/")
        }.to raise_error(WebMock::NetConnectNotAllowedError, %r(Real HTTP connections are disabled. Unregistered request: GET http://www.example.com/))
      end
    end

    describe "is not allowed with exception for localhost" do
      before(:each) do
        WebMock.disable_net_connect!(allow_localhost: true)
      end

      it "should return stubbed response if request was stubbed" do
        stub_request(:get, "www.example.com").to_return(body: "abc")
        expect(http_request(:get, "http://www.example.com/").body).to eq("abc")
      end

      it "should raise exception if request was not stubbed" do
        expect {
          http_request(:get, "http://www.example.com/")
        }.to raise_error(WebMock::NetConnectNotAllowedError, %r(Real HTTP connections are disabled. Unregistered request: GET http://www.example.com/))
      end

      it "should make a real request to localhost" do
        expect {
          http_request(:get, "http://localhost:12345/")
        }.to raise_error(connection_refused_exception_class)
      end

      it "should make a real request to 127.0.0.1" do
        expect {
          http_request(:get, "http://127.0.0.1:12345/")
        }.to raise_error(connection_refused_exception_class)
      end

      it "should make a real request to 0.0.0.0" do
        expect {
          http_request(:get, "http://0.0.0.0:12345/")
        }.to raise_error(connection_refused_exception_class)
      end
    end

    describe "is not allowed, with exceptions" do
      describe "allowing by host string" do
        before :each do
          WebMock.disable_net_connect!(allow: HTTP_STATUS_SERVICE)
        end

        context "when the host is not allowed" do
          it "should return stubbed response if request was stubbed" do
            stub_request(:get, 'disallowed.example.com/foo').to_return(body: "abc")
            expect(http_request(:get, 'http://disallowed.example.com/foo').body).to eq("abc")
          end

          it "should raise exception if request was not stubbed" do
            expect {
              http_request(:get, 'http://disallowed.example.com/')
            }.to raise_error(WebMock::NetConnectNotAllowedError, %r(Real HTTP connections are disabled. Unregistered request: GET http://disallowed.example.com))
          end
        end

        context "when the host is allowed" do
          it "should return stubbed response if request was stubbed" do
            stub_request(:get, "#{HTTP_STATUS_SERVICE}/200").to_return(body: "abc")
            expect(http_request(:get, "#{HTTP_STATUS_SERVICE}/200").body).to eq("abc")
          end

          # WARNING: this makes a real HTTP request!
          it "should make a real request to allowed host", net_connect: true do
            expect(http_request(:get, "#{HTTP_STATUS_SERVICE}/200").status).to eq('200')
          end
        end
      end

      describe "allowing by host:port string" do
        def replace_with_different_port(uri)
          uri.sub(%r{:(\d+)}){|m0, m1| ':' + ($~[1].to_i + 1).to_s }
        end

        let(:allowed_host_with_port) { WebMockServer.instance.host_with_port }
        let(:disallowed_host_with_port) { replace_with_different_port(allowed_host_with_port) }

        before :each do
          WebMock.disable_net_connect!(allow: allowed_host_with_port)
        end

        context "when the host is not allowed" do
          it "should return stubbed response if request was stubbed" do
            request_url = "http://#{disallowed_host_with_port}/foo"
            stub_request(:get, request_url).to_return(body: "abc")
            expect(http_request(:get, request_url).body).to eq("abc")
          end

          it "should raise exception if request was not stubbed" do
            request_url = "http://#{disallowed_host_with_port}/foo"
            expect {
              http_request(:get, request_url)
            }.to raise_error(WebMock::NetConnectNotAllowedError, %r(Real HTTP connections are disabled. Unregistered request: GET #{request_url}))
          end
        end

        context "when the host is allowed" do
          it "should return stubbed response if request was stubbed" do
            request_url = "http://#{allowed_host_with_port}/foo"
            stub_request(:get, request_url).to_return(body: "abc")
            expect(http_request(:get, request_url).body).to eq('abc')
          end

          it "should make a real request to allowed host", net_connect: true do
            request_url = "http://#{allowed_host_with_port}/foo"
            expect(http_request(:get, request_url).status).to eq('200')
          end
        end
      end

      describe "allowing by scheme:host string" do
        before :each do
          WebMock.disable_net_connect!(allow: HTTP_STATUS_SERVICE)
        end

        context "when the host and scheme is not allowed" do
          it "should return stubbed response if request was stubbed" do
            stub_request(:get, 'https://disallowed.example.com/foo').to_return(body: "abc")
            expect(http_request(:get, 'https://disallowed.example.com/foo').body).to eq("abc")
          end

          it "should raise exception if request was not stubbed" do
            expect {
              http_request(:get, 'https://disallowed.example.com/')
            }.to raise_error(WebMock::NetConnectNotAllowedError, %r(Real HTTP connections are disabled. Unregistered request: GET https://disallowed.example.com))
          end

          it "should raise exception if request was made to different port" do
            expect {
              http_request(:get, "#{HTTP_STATUS_SERVICE}:8080/")
            }.to raise_error(WebMock::NetConnectNotAllowedError, %r(Real HTTP connections are disabled. Unregistered request: GET #{HTTP_STATUS_SERVICE}:8080))
          end

          [%w[http https], %w[https http]].each do |allowed_scheme, request_scheme|
            it "should raise exception if request was made to different scheme when #{allowed_scheme} is allowed" do
              WebMock.disable_net_connect!(allow: "#{allowed_scheme}://www.example.com")
              request_url = "#{request_scheme}://www.example.com/"
              expect {
                http_request(:get, request_url)
              }.to raise_error(WebMock::NetConnectNotAllowedError, %r(Real HTTP connections are disabled. Unregistered request: GET #{Regexp.escape(request_url)}))
            end
          end
        end

        context "when the host is allowed" do
          it "should return stubbed response if request was stubbed" do
            stub_request(:get, "#{HTTP_STATUS_SERVICE}/").to_return(body: "abc")
            expect(http_request(:get, "#{HTTP_STATUS_SERVICE}/").body).to eq("abc")
          end

          it "should make a real request to allowed host with scheme", net_connect: true do
            method = http_library == :httpclient ? :head : :get #https://github.com/nahi/httpclient/issues/299
            expect(http_request(method, "#{HTTP_STATUS_SERVICE}/").status).to eq('200')
          end

          it "should make a real request to allowed host with scheme and port", net_connect: true do
            method = http_library == :httpclient ? :head : :get
            expect(http_request(method, "#{HTTP_STATUS_SERVICE}:80/").status).to eq('200')
          end
        end
      end

      describe "allowing by regular expression" do
        before :each do
          WebMock.disable_net_connect!(allow: %r{#{HTTP_STATUS_SERVICE}})
        end

        context "when the host is not allowed" do
          it "should return stubbed response if request was stubbed" do
            stub_request(:get, 'disallowed.example.com/foo').to_return(body: "abc")
            expect(http_request(:get, 'http://disallowed.example.com/foo').body).to eq("abc")
          end

          it "should raise exception if request was not stubbed" do
            expect {
              http_request(:get, 'http://disallowed.example.com/')
            }.to raise_error(WebMock::NetConnectNotAllowedError, %r(Real HTTP connections are disabled. Unregistered request: GET http://disallowed.example.com))
          end
        end

        context "when the host is allowed" do
          it "should return stubbed response if request was stubbed" do
            stub_request(:get, "#{HTTP_STATUS_SERVICE}/200").to_return(body: "abc")
            expect(http_request(:get, "#{HTTP_STATUS_SERVICE}/200").body).to eq("abc")
          end

          # WARNING: this makes a real HTTP request!
          it "should make a real request to allowed host", net_connect: true do
            expect(http_request(:get, "#{HTTP_STATUS_SERVICE}/200").status).to eq('200')
          end

          it "should make a real request if request is allowed by path regexp and url contains default port", net_connect: true do
            path = "#{HTTP_STATUS_SERVICE.sub(%r{^http://},'')}/200"
            WebMock.disable_net_connect!(allow: %r{#{path}})
            method = http_library == :httpclient ? :head : :get
            expect(http_request(method, "#{HTTP_STATUS_SERVICE}:80/200").status).to eq('200')
          end
        end
      end

      describe "allowing by a callable" do
        before :each do
          WebMock.disable_net_connect!(allow: lambda{|url| url.to_str.include?(HTTP_STATUS_SERVICE) })
        end

        context "when the host is not allowed" do
          it "should return stubbed response if request was stubbed" do
            stub_request(:get, 'disallowed.example.com/foo').to_return(body: "abc")
            expect(http_request(:get, 'http://disallowed.example.com/foo').body).to eq("abc")
          end

          it "should raise exception if request was not stubbed" do
            expect {
              http_request(:get, 'http://disallowed.example.com/')
            }.to raise_error(WebMock::NetConnectNotAllowedError, %r(Real HTTP connections are disabled. Unregistered request: GET http://disallowed.example.com))
          end
        end

        context "when the host is allowed" do
          it "should return stubbed response if request was stubbed" do
            stub_request(:get, "#{HTTP_STATUS_SERVICE}/200").to_return(body: "abc")
            expect(http_request(:get, "#{HTTP_STATUS_SERVICE}/200").body).to eq("abc")
          end

          # WARNING: this makes a real HTTP request!
          it "should make a real request to allowed host", net_connect: true do
            expect(http_request(:get, "#{HTTP_STATUS_SERVICE}/200").status).to eq('200')
          end
        end
      end

      describe "allowing by a list of the above" do
        before :each do
          WebMock.disable_net_connect!(allow: [lambda{|_| false }, %r{foobar}, HTTP_STATUS_SERVICE])
        end

        context "when the host is not allowed" do
          it "should return stubbed response if request was stubbed" do
            stub_request(:get, 'disallowed.example.com/foo').to_return(body: "abc")
            expect(http_request(:get, 'http://disallowed.example.com/foo').body).to eq("abc")
          end

          it "should raise exception if request was not stubbed" do
            expect {
              http_request(:get, 'http://disallowed.example.com/')
            }.to raise_error(WebMock::NetConnectNotAllowedError, %r(Real HTTP connections are disabled. Unregistered request: GET http://disallowed.example.com))
          end
        end

        context "when the host is allowed" do
          it "should return stubbed response if request was stubbed" do
            stub_request(:get, "#{HTTP_STATUS_SERVICE}/200").to_return(body: "abc")
            expect(http_request(:get, "#{HTTP_STATUS_SERVICE}/200").body).to eq("abc")
          end

          # WARNING: this makes a real HTTP request!
          it "should make a real request to allowed host", net_connect: true do
            expect(http_request(:get, "#{HTTP_STATUS_SERVICE}/200").status).to eq('200')
          end
        end
      end

    end
  end
end
