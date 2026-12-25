require 'spec_helper'
require 'acceptance/webmock_shared'
require 'acceptance/excon/excon_spec_helper'

describe "Excon" do
  include ExconSpecHelper
  include_context "with WebMock", :no_url_auth, :literal_symbol_headers

  it 'joins Set-Cookie values into one header and lists each in :cookies, as Excon does' do
    cookies = ["z=1; Expires=Wed, 21 Oct 2026 07:28:00 GMT", "a=2"]
    stub_request(:get, "www.example.com").to_return(headers: {"Set-Cookie" => cookies})
    response = Excon.get("http://www.example.com")
    expect(response.headers["Set-Cookie"]).to eq(cookies.join(", "))
    expect(response[:cookies]).to eq(cookies)
  end

  it "keeps the cookies of a stub when a response's cookies are changed" do
    cookies = ["z=1", "a=2"]
    stub_request(:get, "www.example.com").to_return(headers: {"Set-Cookie" => cookies})
    Excon.get("http://www.example.com")[:cookies].shift
    response = Excon.get("http://www.example.com")
    expect([response.headers["Set-Cookie"], response[:cookies]]).to eq(["z=1, a=2", cookies])
  end

  it "joins cookies in incompatible encodings as bytes" do
    cookies = ["a=caf\u00E9", "b=\xFF".b]
    stub_request(:get, "www.example.com").to_return(headers: {"Set-Cookie" => cookies})
    response = Excon.get("http://www.example.com")
    expect(response.headers["Set-Cookie"]).to eq("a=caf\xC3\xA9, b=\xFF".b)
    expect(response[:cookies]).to eq(cookies)
  end

  describe 'a real response with several cookies' do
    include LocalHTTPServer

    after { WebMock.reset_callbacks }

    it 'gives callbacks each cookie, as Excon lists them' do
      recorded = nil
      WebMock.after_request { |_request, response| recorded = response.headers["Set-Cookie"] }
      raw = "HTTP/1.1 200 OK\r\nSet-Cookie: z=1; Expires=Wed, 21 Oct 2026 07:28:00 GMT\r\nSet-Cookie: a=2\r\n" \
        "Content-Length: 0\r\nConnection: close\r\n\r\n"
      capture_requests(response: raw) { |port| Excon.get("http://127.0.0.1:#{port}/") }
      expect(recorded).to eq(["z=1; Expires=Wed, 21 Oct 2026 07:28:00 GMT", "a=2"])
    end

    it "doesn't let a callback change the cookies the application gets" do
      WebMock.after_request { |_request, response| response.headers["Set-Cookie"].each { |cookie| cookie.replace("redacted") } }
      raw = "HTTP/1.1 200 OK\r\nSet-Cookie: z=1\r\nSet-Cookie: a=2\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
      response = nil
      capture_requests(response: raw) { |port| response = Excon.get("http://127.0.0.1:#{port}/") }
      expect(response[:cookies]).to eq(["z=1", "a=2"])
    end
  end

  it 'lists a single Set-Cookie value in :cookies' do
    stub_request(:get, "www.example.com").to_return(headers: {"Set-Cookie" => "a=1"})
    response = Excon.get("http://www.example.com")
    expect([response.headers["Set-Cookie"], response[:cookies]]).to eq(["a=1", ["a=1"]])
  end

  it 'should allow Excon requests to use query hash paramters' do
    stub_request(:get, "http://example.com/resource/?a=1&b=2").to_return(body: "abc")
    expect(Excon.new('http://example.com').get(path: "resource/", query: {a: 1, b: 2}).body).to eq("abc")
  end

  it 'should support Excon :expects options' do
    stub_request(:get, "http://example.com/").to_return(body: 'a')
    expect { Excon.new('http://example.com').get(expects: 204) }.to raise_error(Excon::Errors::OK)
  end

  context "with response_block" do
    it "delivers body_chunks in order with unknown length" do
      url = 'http://example.com/'
      stub_request(:get, url).to_return(body_chunks: ["ab", "c"])
      calls = []
      response = Excon.get(url, response_block: lambda { |part, remaining, total|
        calls << [part.dup, remaining, total]
        part.clear
      })
      expect(calls).to eq([["ab", nil, nil], ["c", nil, nil]])
      expect(response.body).to eq("")
      expect(Excon.get(url).body).to eq("abc")
    end

    it "respects chunk_size and counts bytes when Content-Length is known" do
      url = 'http://example.com/'
      stub_request(:get, url).to_return(body_chunks: ["a", "\u00E9b"], headers: {"Content-Length" => "4"})
      calls = []
      Excon.get(url, chunk_size: 2, response_block: ->(*args) { calls << args })
      expect(calls).to eq([["a", 3, 4], ["\u00E9".b, 1, 4], ["b", 0, 4]])
    end

    ["chunked", "gzip, chunked", ["gzip", "chunked"]].each do |encoding|
      it "uses the wire chunks and unknown length for Transfer-Encoding #{encoding.inspect}" do
        url = 'http://example.com/'
        stub_request(:get, url).to_return(body_chunks: ["ab", "cd"], headers: {"Transfer-Encoding" => encoding})
        calls = []
        Excon.get(url, chunk_size: 1, response_block: ->(*args) { calls << args })
        expect(calls).to eq([["ab", nil, nil], ["cd", nil, nil]])
      end
    end

    it "keeps the body on an unexpected status for error handling" do
      url = 'http://example.com/'
      stub_request(:get, url).to_return(status: 404, body_chunks: ["miss", "ing"])
      calls = []
      expect { Excon.get(url, expects: 200, response_block: ->(*args) { calls << args }) }.
        to raise_error(Excon::Errors::NotFound) { |error| expect(error.response.body).to eq("missing") }
      expect(calls).to be_empty
    end

    it "delivers pipelined responses after all requests have been sent" do
      events = []
      stub_request(:get, "example.com/first").to_return(body_chunks: ["a", "b"])
      stub_request(:get, "example.com/second").to_return do
        events << :second_requested
        {body_chunks: ["c", "d"]}
      end
      callback = ->(part, _, _) { events << part }
      responses = Excon.new("http://example.com").requests([
        {method: :get, path: "/first", response_block: callback},
        {method: :get, path: "/second", response_block: callback}
      ])
      expect(events).to eq([:second_requested, "a", "b", "c", "d"])
      expect(responses.map(&:body)).to eq(["", ""])
    end

    it "skips body callbacks for a HEAD request" do
      url = 'http://example.com/'
      stub_request(:head, url).to_return(body_chunks: ["ab"])
      calls = []
      response = Excon.head(url, response_block: ->(*args) { calls << args })
      expect([calls, response.body]).to eq([[], ""])
    end

    it "should support excon response_block for real requests", net_connect: true do
      a = []
      WebMock.allow_net_connect!
      r = Excon.new("#{HTTP_STATUS_SERVICE}/200", headers: { "Accept" => "*" }).
        get(response_block: lambda {|e, remaining, total| a << e}, chunk_size: 1)
      expect(a).to eq(["2", "0", "0", " ", "O", "K"])
      expect(r.body).to eq("")
    end

    it "should support excon response_block" do
      a = []
      stub_request(:get, "http://example.com/").to_return(body: "abc")
      r = Excon.new('http://example.com').get(response_block: lambda {|e, remaining, total| a << e}, chunk_size: 1)
      expect(a).to eq(['a', 'b', 'c'])
      expect(r.body).to eq("")
    end

    it "should invoke callbacks with response body even if a real request is made", net_connect: true do
      a = []
      WebMock.allow_net_connect!
      response = nil
      WebMock.after_request { |_, res|
        response = res
      }
      r = Excon.new("#{HTTP_STATUS_SERVICE}/200", headers: { "Accept" => "*" }).
        get(response_block: lambda {|e, remaining, total| a << e}, chunk_size: 1)
      expect(response.body).to eq("200 OK")
      expect(a).to eq(["2", "0", "0", " ", "O", "K"])
      expect(r.body).to eq("")
    end
  end

  let(:file) { File.new(__FILE__) }
  let(:file_contents) { File.read(__FILE__) }

  it 'keeps absent and empty request bodies distinct in the history' do
    url = "http://example.com/upload"
    stub_request(:post, url)
    [nil, "", nil].each { |body| Excon.post(url, body: body) }
    expect(executed_requests.map(&:body)).to eq([nil, "", nil])
  end

  it 'handles file uploads correctly' do
    stub_request(:put, "http://example.com/upload").with(body: file_contents)

    yielded_request_body = nil
    WebMock.after_request do |req, res|
      yielded_request_body = req.body
    end

    Excon.new("http://example.com").put(path: "upload", body: file)

    expect(yielded_request_body).to eq(file_contents)
  end

  describe '.request_params_from' do

    it 'rejects invalid request keys' do
      request_params = WebMock::HttpLibAdapters::ExconAdapter.request_params_from(body: :keep, fake: :reject)
      expect(request_params).to eq(body: :keep)
    end

  end

  describe "proxy matching" do
    def get_through_proxy(proxy)
      options = proxy ? {proxy: proxy} : {}
      Excon.new("http://www.example.com", options).get.body
    end

    include_examples "proxy matching"

    it "records a proxy set through Excon's socks5_proxy option", if: Excon::VALID_CONNECTION_KEYS.include?(:socks5_proxy) do
      url = "http://api.example.test/"
      stub_request(:get, url).with(proxy: "socks5://proxy.test:1080").to_return(body: "proxied")
      stub_request(:get, url).with(proxy: nil).to_return(body: "direct")

      expect(Excon.new(url, socks5_proxy: "proxy.test").get.body).to eq("proxied")
    end

    context "with a SOCKS proxy", if: Excon::VALID_CONNECTION_KEYS.include?(:socks5_proxy) do
      let(:url) { "http://api.example.test/" }
      let(:http_proxy) { "http://http-proxy.test:3128" }

      it "selects SOCKS when both an HTTP proxy and a SOCKS proxy are configured" do
        stub_request(:get, url).with(proxy: "socks5://socks.test:1080").to_return(body: "socks")
        stub_request(:get, url).with(proxy: http_proxy).to_return(body: "http")
        expect(Excon.new(url, proxy: http_proxy, socks5_proxy: "socks.test").get.body).to eq("socks")
      end

      it "preserves percent signs in SOCKS credentials as Excon sends them" do
        stub_request(:get, url).with(proxy: {username: "user%40", password: "pass%3A%"})
        Excon.new(url, socks5_proxy: "socks5://user%40:pass%3A%@socks.test").get
      end

      it "keeps a Unix socket proxy ahead of SOCKS" do
        stub_request(:get, url).to_return(body: "unix")
        stub_request(:get, url).with(proxy: "socks5://socks.test").to_return(body: "socks")
        expect(Excon.new(url, proxy: "unix:///tmp/webmock-proxy.sock", socks5_proxy: "socks.test").get.body).to eq("unix")
      end
    end

    it "keeps the original explicit proxy across redirects when http_proxy is set" do
      previous = ENV["http_proxy"]
      ENV["http_proxy"] = "http://environment.test:3128"
      base = "http://api.example.test"
      middleware = Excon.defaults[:middlewares] + [Excon::Middleware::RedirectFollower]
      [nil, "http://explicit.test:3128"].each do |proxy|
        stub_request(:get, "#{base}/one").with(proxy: proxy).to_return(status: 302, headers: {Location: "#{base}/two"})
        stub_request(:get, "#{base}/two").with(proxy: proxy).to_return(body: "followed")
        expect(Excon.new(base, proxy: proxy, middlewares: middleware).get(path: "/one").body).to eq("followed")
        assert_requested(:get, "#{base}/two", proxy: proxy, times: 1)
      end
    ensure
      ENV["http_proxy"] = previous
    end

    it "ignores an environment proxy and retains the explicitly configured endpoint" do
      previous = ENV["http_proxy"]
      ENV["http_proxy"] = "http://environment.test:3128"
      url = "http://api.example.test/"
      stub_request(:get, url).with(proxy: nil).to_return(body: "environment only")
      stub_request(:get, url).with(proxy: "explicit.test:3128").to_return(body: "explicit")
      expect(Excon.new(url).get.body).to eq("environment only")
      expect(Excon.new(url, proxy: "http://explicit.test:3128").get.body).to eq("explicit")
    ensure
      ENV["http_proxy"] = previous
    end
  end

end
