require 'spec_helper'
require 'acceptance/webmock_shared'

unless RUBY_PLATFORM =~ /java/
  require 'acceptance/curb/curb_spec_helper'
  require 'zlib'
  require 'tempfile'

  shared_examples_for "Curb" do
    include CurbSpecHelper

    include_examples "with WebMock", :literal_symbol_headers

    describe "when doing PUTs" do
      it "should stub them" do
        stub_request(:put, "www.example.com").with(body: "01234")
        expect(http_request(:put, "http://www.example.com", body: "01234").
          status).to eq("200")
      end
    end
  end

  describe "Curb features" do
    before(:each) do
      WebMock.disable_net_connect!
      WebMock.reset!
    end

    it "uses Curb's useragent option unless an explicit User-Agent header overrides it" do
      WebMock.disable_net_connect!(allow: :selenium)
      curl = Curl::Easy.new("http://#{WebMockServer.instance.host_with_port}/")
      curl.useragent = "selenium/4.55"
      curl.perform
      expect(curl.response_code).to eq(200)
      curl.headers = {"user-agent" => "Ruby"}
      expect { curl.perform }.to raise_error(WebMock::NetConnectNotAllowedError)
      curl.headers = ["User-Agent: Ruby", "user-agent: selenium/4.55"]
      expect { curl.perform }.to raise_error(WebMock::NetConnectNotAllowedError)
      curl.headers = ["User-Agent;"]
      expect { curl.perform }.to raise_error(WebMock::NetConnectNotAllowedError)
      curl.headers = ["User-Agent"]
      curl.perform
      expect(curl.response_code).to eq(200)
    end

    it "gives each Set-Cookie value a header line of its own, as servers send them" do
      stub_request(:get, "www.example.com").
        to_return(headers: {"Set-Cookie" => ["z=1; Expires=Wed, 21 Oct 2026 07:28:00 GMT", "a=2"], "X-Multi" => ["b", "a"]})
      lines = []
      curl = Curl::Easy.new("http://www.example.com")
      curl.on_header { |line| lines << line; line.bytesize }
      curl.perform

      expected = ["Set-Cookie: z=1; Expires=Wed, 21 Oct 2026 07:28:00 GMT", "Set-Cookie: a=2"]
      expect(curl.header_str.lines.grep(/\ASet-Cookie/).map(&:strip)).to eq(expected)
      expect(lines.grep(/\ASet-Cookie/).map(&:strip)).to eq(expected)
      expect(curl.header_str.lines.grep(/\AX-Multi/).map(&:strip)).to eq(["X-Multi: a, b"])
    end

    it "records the bytes of a file upload without retaining or consuming its handle" do
      url = "http://example.com/upload"
      path = File.expand_path("../../fixtures/test.txt", __dir__)
      contents = File.binread(path)
      File.open(path, "r:UTF-8:UTF-16LE") do |file|
        stub = stub_request(:put, url).with(body: contents) { |req| req.body.equal?(file) }
        stub.to_return { |req| {body: req.body.path} }
        curl = Curl::Easy.new(url)
        curl.put_data = file
        curl.perform
        expect(curl.body_str).to eq(path)
        expect(file.pos).to eq(0)
        assert_requested(stub)
      end
      expect(executed_requests.last.body).to eq(contents)
    end

    it "matches an upload file by identity" do
      url = "http://example.com/upload"
      File.open(__FILE__, "rb") do |file|
        stub = stub_request(:put, url).with(body: file).to_return(body: "matched")
        curl = Curl::Easy.new(url)
        curl.http_put(file)
        expect(curl.body_str).to eq("matched")
        assert_requested(stub)
      end
    end

    it "preserves pushed-back bytes when the upload is larger than the IO buffer" do
      url = "http://example.com/upload"
      payload = "ab".b * 25_000
      expected = "Z".b + payload.byteslice(1..-1)
      stub_request(:put, url).with(body: expected)
      Tempfile.create("upload") do |file|
        file.binmode
        file.write(payload)
        file.rewind
        file.getbyte
        file.ungetbyte("Z")
        Curl::Easy.new(url).http_put(file)
        expect(file.read).to eq(expected)
      end
      expect(executed_requests.last.body).to eq(expected)
    end

    it "keeps the upload position after buffered writes to a tempfile" do
      url = "http://example.com/upload"
      stub_request(:put, url)
      Tempfile.create("upload") do |file|
        file.write("abc")
        Curl::Easy.new(url).http_put(file)
        expect(file.pos).to eq(3)
      end
      expect(executed_requests.last.body).to eq("")
    end

    it "records a StringIO upload from its current position" do
      url = "http://example.com/upload"
      stub_request(:put, url)
      stream = StringIO.new(+"prefix-data")
      stream.pos = 7
      Curl::Easy.new(url).http_put(stream)
      expect(stream.pos).to eq(7)
      stream.string.replace("changed")
      expect(executed_requests.last.body).to eq("data")
    end

    it "can send a bodyless PUT after a file passed to http_put has closed" do
      url = "http://example.com/upload"
      stub_request(:put, url)
      curl = Curl::Easy.new(url)
      File.open(__FILE__, "rb") { |file| curl.http_put(file) }
      curl.http_put
      expect(executed_requests.last.body.to_s).to be_empty
    end

    it "can send a bodyless PUT after performing a configured file upload" do
      url = "http://example.com/upload"
      stub_request(:put, url)
      curl = Curl::Easy.new(url)
      File.open(__FILE__, "rb") do |file|
        curl.put_data = file
        curl.perform
      end
      curl.http_put
      expect(executed_requests.last.body.to_s).to be_empty
    end

    it "discards a one-off PUT body even when the request fails" do
      url = "http://example.com/upload"
      curl = Curl::Easy.new(url)
      expect { curl.http_put("first") }.to raise_error(WebMock::NetConnectNotAllowedError)
      stub_request(:put, url)
      curl.http_put
      expect(executed_requests.last.body.to_s).to be_empty
    end

    it "captures a stringifiable PUT body when it is assigned" do
      url = "http://example.com/upload"
      curl = Curl::Easy.new(url)
      data = {label: [+"first"]}
      expected = data.to_s
      stub_request(:put, url)
      curl.put_data = data
      data[:label].first.replace("second")
      curl.perform

      expect(executed_requests.last.body).to eq(expected)
      executed_requests.last.body.replace("third")
      expect(data[:label]).to eq(["second"])
      expect(executed_requests.last.body).to eq(expected)
    end

    it "forgets the previous upload when the handle is reset" do
      url = "http://example.com/upload"
      stub_request(:put, url)
      curl = Curl::Easy.new(url)
      File.open(__FILE__, "rb") { |file| curl.http_put(file) }
      curl.reset
      curl.url = url
      curl.http_put
      expect(executed_requests.last.body.to_s).to be_empty
    end

    it "respects Content-Length when recording a stream upload" do
      url = "http://example.com/upload"
      stub_request(:put, url).with(body: "abc")
      curl = Curl::Easy.new(url)
      curl.headers["Content-Length"] = "3"
      stream = StringIO.new("abcdef")
      curl.http_put(stream)
      expect(stream.pos).to eq(0)
      expect(executed_requests.last.body).to eq("abc")
    end

    it "diffs the uploaded bytes without advancing the stream" do
      url = "http://example.com/upload"
      stub_request(:put, url).with(body: "item\n10\n")
      curl = Curl::Easy.new(url)
      curl.headers["Content-Type"] = "text/plain"
      curl.headers["Content-Length"] = "8"
      stream = StringIO.new("prefix:item\n11\nsuffix")
      stream.pos = 7
      expect { curl.http_put(stream) }.to raise_error(WebMock::NetConnectNotAllowedError) { |error|
        expect(error.message).to include("Body diff (- expected, + actual):\n@@ -2 +2 @@\n-10\n+11\n")
      }
      expect(stream.pos).to eq(7)
    end

    it "records multipart PUT fields and gives live stubs the original field" do
      url = "http://example.com/upload"
      field = Curl::PostField.content("label", +"hello", "text/plain")
      curl = Curl::Easy.new(url)
      curl.multipart_form_post = true
      stub = stub_request(:put, url).with { |req| req.body.equal?(field) }
      2.times { curl.http_put(field) }
      assert_requested(stub, times: 2)
      field.content.replace("changed")
      snapshot = executed_requests.first.body
      expect([snapshot.name, snapshot.content, snapshot.content_type]).to eq(["label", "hello", "text/plain"])
      expect(snapshot.to_s).to eq("label=hello")
      snapshot.content.replace("edited")
      expect(a_request(:put, url).with { |req| req.body.content == "hello" }).to have_been_made.twice
    end

    it "records a list of multipart fields without invoking upload blocks again" do
      url = "http://example.com/upload"
      calls = 0
      field = Curl::PostField.file("upload", "remote.txt") { calls += 1; "bytes" }
      curl = Curl::Easy.new(url)
      curl.multipart_form_post = true
      stub_request(:put, url)
      curl.http_put([field, Curl::PostField.content("label", "hello")])
      recorded = executed_requests.last.body
      expect(recorded.map(&:name)).to eq(["upload", "label"])
      expect(recorded.first.remote_file).to eq("remote.txt")
      expect(calls).to eq(1)
    end

    it "restores pushed-back gzip bytes after inspecting a limited upload" do
      url = "http://example.com/upload"
      stub_request(:put, url).with(body: "Zb")
      curl = Curl::Easy.new(url)
      curl.headers["Content-Length"] = "2"
      Zlib::GzipReader.wrap(StringIO.new(Zlib.gzip("abc"))) do |reader|
        reader.read(1)
        reader.ungetbyte("Z")
        curl.http_put(reader)
        expect(reader.read).to eq("Zbc")
      end
      expect(executed_requests.last.body).to eq("Zb")
    end

    it "reads a gzip upload through the reader and restores its uncompressed position" do
      url = "http://example.com/upload"
      stub_request(:put, url).with(body: "payload")
      source = StringIO.new(Zlib.gzip("prefix:payload"))
      Zlib::GzipReader.wrap(source) do |reader|
        reader.read(7)
        Curl::Easy.new(url).http_put(reader)
        expect(reader.read).to eq("payload")
      end
      expect(executed_requests.last.body).to eq("payload")
    end

    it "leaves a pipe available for Curb to read" do
      url = "http://example.com/upload"
      stub_request(:put, url)
      IO.pipe do |reader, writer|
        writer.write("data")
        writer.close
        Curl::Easy.new(url).http_put(reader)
        expect(reader.read).to eq("data")
        expect(executed_requests.last.body).to eq(reader.to_s)
      end
    end

    describe "callbacks" do
      before(:each) do
        @curl = Curl::Easy.new
        @curl.url = "http://example.com"
      end

      describe 'on_debug' do
        it "should call on_debug" do
          stub_request(:any, "example.com").
            to_return_json(headers: { 'Server' => 'nginx' }, body: { hello: :world })

          test = []

          @curl.on_debug do |message, operation|
            test << "#{operation} -> #{message}"
          end
          @curl.headers['Content-Type'] = 'application/json'
          @curl.http_post({ hello: :world }.to_json)

          expect(test).to_not be_empty
        end
      end

      it "should call on_success with 2xx response" do
        body = "on_success fired"
        stub_request(:any, "example.com").to_return(body: body)

        test = nil
        @curl.on_success do |c|
          test = c.body_str
        end
        @curl.http_get
        expect(test).to eq(body)
      end

      it "should call on_missing with 4xx response" do
        response_code = 403
        stub_request(:any, "example.com").
          to_return(status: [response_code, "None shall pass"])

        test = nil
        @curl.on_missing do |c, code|
          test = code
        end
        @curl.http_get
        expect(test).to eq(response_code)
      end

      it "should call on_failure with 5xx response" do
        response_code = 599
        stub_request(:any, "example.com").
          to_return(status: [response_code, "Server On Fire"])

        test = nil
        @curl.on_failure do |c, code|
          test = code
        end
        @curl.http_get
        expect(test).to eq(response_code)
      end

      it "should call on_body when response body is read" do
        body = "on_body fired"
        stub_request(:any, "example.com").
          to_return(body: body)

        test = nil
        @curl.on_body do |data|
          test = data
        end
        @curl.http_get
        expect(test).to eq(body)
      end

      it "delivers body_chunks separately and uses the next response on a reused handle" do
        stub_request(:get, "example.com").to_return({body_chunks: ["ab", "cd"]}, {body: "next"})
        seen = []
        @curl.on_body do |chunk|
          seen << chunk
          chunk.bytesize
        end
        @curl.http_get
        expect(@curl.body_str).to be_nil
        @curl.http_get
        expect(seen).to eq(["ab", "cd", "next"])
      end

      it "should call on_body for each chunk with chunked response" do
        stub_request(:any, "example.com").
          to_return(body: ["first_chunk", "second_chunk"],
                    headers: {"Transfer-Encoding" => "chunked"})

        test = []
        @curl.on_body do |data|
          test << data
        end
        @curl.http_get
        expect(test).to eq(["first_chunk", "second_chunk"])
      end

      it "stops delivering body_chunks when the handler returns a short count" do
        stub_request(:get, "example.com").to_return(body_chunks: ["ab", "cd"])
        seen = []
        @curl.on_body do |chunk|
          seen << chunk
          0
        end
        expect { @curl.http_get }.to raise_error(Curl::Err::WriteError)
        expect(@curl.last_result).to eq(23)
        expect(seen).to eq(["ab"])
      end

      it "skips body_chunks on a 304 and on a HEAD request" do
        stub_request(:get, "example.com").to_return(status: 304, body_chunks: ["ignored"])
        stub_request(:head, "example.com").to_return(body_chunks: ["ignored"])
        @curl.on_body { |chunk| raise "unexpected chunk #{chunk.inspect}" }
        @curl.http_get
        @curl.http_head
      end

      it "should call on_header when response headers are read" do
        stub_request(:any, "example.com").
          to_return(headers: {one: 1})

        test = []
        @curl.on_header do |data|
          test << data
        end
        @curl.http_get
        expect(test).to eq([
          "HTTP/1.1 200 \r\n",
          'One: 1'
        ])
      end

      it "should call on_complete when request is complete" do
        body = "on_complete fired"
        stub_request(:any, "example.com").to_return(body: body)

        test = nil
        @curl.on_complete do |curl|
          test = curl.body_str
        end
        @curl.http_get
        expect(test).to eq(body)
      end

      it "should call on_progress when portion of response body is read" do
        stub_request(:any, "example.com").to_return(body: "01234")

        test = nil
        @curl.on_progress do |*args|
          expect(args.length).to eq(4)
          args.each {|arg| expect(arg.is_a?(Float)).to eq(true) }
          test = true
        end
        @curl.http_get
        expect(test).to eq(true)
      end

      it "should call callbacks in correct order on successful request" do
        stub_request(:any, "example.com")
        order = []
        @curl.on_success {|*args| order << :on_success }
        @curl.on_missing {|*args| order << :on_missing }
        @curl.on_failure {|*args| order << :on_failure }
        @curl.on_header {|*args| order << :on_header }
        @curl.on_body {|*args| order << :on_body }
        @curl.on_complete {|*args| order << :on_complete }
        @curl.on_progress {|*args| order << :on_progress }
        @curl.http_get

        expect(order).to eq([:on_progress,:on_header,:on_body,:on_complete,:on_success])
      end

      it "should call callbacks in correct order on failed request" do
        stub_request(:any, "example.com").to_return(status: [500, ""])
        order = []
        @curl.on_success {|*args| order << :on_success }
        @curl.on_missing {|*args| order << :on_missing }
        @curl.on_failure {|*args| order << :on_failure }
        @curl.on_header {|*args| order << :on_header }
        @curl.on_body {|*args| order << :on_body }
        @curl.on_complete {|*args| order << :on_complete }
        @curl.on_progress {|*args| order << :on_progress }
        @curl.http_get

        expect(order).to eq([:on_progress,:on_header,:on_body,:on_complete,:on_failure])
      end

      it "should call callbacks in correct order on missing request" do
        stub_request(:any, "example.com").to_return(status: [403, ""])
        order = []
        @curl.on_success {|*args| order << :on_success }
        @curl.on_missing {|*args| order << :on_missing }
        @curl.on_failure {|*args| order << :on_failure }
        @curl.on_header {|*args| order << :on_header }
        @curl.on_body {|*args| order << :on_body }
        @curl.on_complete {|*args| order << :on_complete }
        @curl.on_progress {|*args| order << :on_progress }
        @curl.http_get

        expect(order).to eq([:on_progress,:on_header,:on_body,:on_complete,:on_missing])
      end
    end

    describe '#last_effective_url' do
      before(:each) do
        @curl = Curl::Easy.new
        @curl.url = "http://example.com"
      end

      context 'when not following redirects' do
        before { @curl.follow_location = false }

        it 'should be the same as #url even with a location header' do
          stub_request(:any, 'example.com').
            to_return(body: "abc",
                      status: 302,
                      headers: { 'Location' => 'http://www.example.com' })

          @curl.http_get
          expect(@curl.last_effective_url).to eq('http://example.com')
        end
      end

      context 'when following redirects' do
        before { @curl.follow_location = true }

        it "delivers the final response's body_chunks only once" do
          stub_request(:get, 'example.com').to_return(status: 302, headers: {'Location' => 'http://example.com/stream'})
          stub_request(:get, 'example.com/stream').to_return(body_chunks: ['ab', 'cd'])
          chunks = []
          @curl.on_body do |chunk|
            chunks << chunk
            chunk.bytesize
          end
          @curl.http_get
          expect(chunks).to eq(['ab', 'cd'])
        end

        it 'should be the same as #url when no location header is present' do
          stub_request(:any, "example.com")
          @curl.http_get
          expect(@curl.last_effective_url).to eq('http://example.com')
        end

        it 'should be the value of the location header when present' do
          stub_request(:any, 'example.com').
            to_return(headers: { 'Location' => 'http://www.example.com' })
          stub_request(:any, 'www.example.com')

          @curl.http_get
          expect(@curl.last_effective_url).to eq('http://www.example.com')
        end

        it 'should work with more than one redirect' do
          stub_request(:any, 'example.com').
            to_return(headers: { 'Location' => 'http://www.example.com' })
          stub_request(:any, 'www.example.com').
            to_return(headers: { 'Location' => 'http://blog.example.com' })
          stub_request(:any, 'blog.example.com')

          @curl.http_get
          expect(@curl.last_effective_url).to eq('http://blog.example.com')
        end

        it 'should maintain the original url' do
          stub_request(:any, 'example.com').
            to_return(headers: { 'Location' => 'http://www.example.com' })
          stub_request(:any, 'www.example.com')

          @curl.http_get
          expect(@curl.url).to eq('http://example.com')
        end

        it 'should have the redirected-to attrs (body, response code)' do
          stub_request(:any, 'example.com').
            to_return(body: 'request A',
                      status: 302,
                      headers: { 'Location' => 'http://www.example.com' })
          stub_request(:any, 'www.example.com').to_return(body: 'request B')

          @curl.http_get
          expect(@curl.body_str).to eq('request B')
          expect(@curl.response_code).to eq(200)
        end

        it 'should follow more than one redirect' do
          stub_request(:any, 'example.com').
            to_return(headers: { 'Location' => 'http://www.example.com' })
          stub_request(:any, 'www.example.com').
            to_return(headers: { 'Location' => 'http://blog.example.com' })
          stub_request(:any, 'blog.example.com').to_return(body: 'blog post')

          @curl.http_get
          expect(@curl.url).to eq('http://example.com')
          expect(@curl.body_str).to eq('blog post')
        end
      end
    end

    describe "#content_type" do
      before(:each) do
        @curl = Curl::Easy.new
        @curl.url = "http://example.com"
      end

      context "when response includes Content-Type header" do
        it "returns correct content_type" do
          content_type = "application/json"

          stub_request(:any, 'example.com').
            to_return(body: "abc",
                      headers: { 'Content-Type' => content_type })

          @curl.http_get
          expect(@curl.content_type).to eq(content_type)
        end
      end

      context "when response does not include Content-Type header" do
        it "returns nil for content_type" do

          stub_request(:any, 'example.com').
            to_return(body: "abc")

          @curl.http_get
          expect(@curl.content_type).to be_nil
        end
      end
    end

    describe "#chunked_response?" do
      before(:each) do
        @curl = Curl::Easy.new
        @curl.url = "http://example.com"
      end

      it "is true when Transfer-Encoding is 'chunked' and body responds to each" do
        stub_request(:any, 'example.com').
          to_return(body: ["abc", "def"],
                    headers: { 'Transfer-Encoding' => 'chunked' })

        @curl.http_get
        expect(@curl).to be_chunked_response
      end

      it "is false when Transfer-Encoding is not 'chunked'" do
        stub_request(:any, 'example.com').
          to_return(body: ["abc", "def"])

        @curl.http_get
        expect(@curl).not_to be_chunked_response
      end

      it "is false when Transfer-Encoding is 'chunked' but body does not respond to each" do
        stub_request(:any, 'example.com').
          to_return(body: "abc")

        @curl.http_get
        expect(@curl).not_to be_chunked_response
      end
    end
  end

  describe "Webmock with Curb" do
    describe "using #http for requests" do
      it_should_behave_like "Curb"
      include CurbSpecHelper::DynamicHttp

      it "should work with uppercase arguments" do
        stub_request(:get, "www.example.com").to_return(body: "abc")

        c = Curl::Easy.new
        c.url = "http://www.example.com"
        c.http(:GET)
        expect(c.body_str).to eq("abc")
      end

      it "should alias body to body_str" do
        stub_request(:get, "www.example.com").to_return(body: "abc")

        c = Curl::Easy.new
        c.url = "http://www.example.com"
        c.http(:GET)
        expect(c.body).to eq("abc")
      end

      it "should alias code to response_code" do
        stub_request(:get, "www.example.com").to_return(status: 456)

        c = Curl::Easy.new
        c.url = "http://www.example.com"
        c.http(:GET)
        expect(c.code).to eq(456)
      end

      it "supports array headers passed to Curl::Easy" do
        stub_request(:get, "www.example.com").with(headers: {'X-One' => '1'}).to_return(body: "abc")

        c = Curl::Easy.new
        c.url = "http://www.example.com"
        c.headers = ["X-One: 1"]
        c.http(:GET)
        expect(c.body).to eq("abc")
      end

      it "supports headers containing the ':' character" do
        stub_request(:get, "www.example.com").with(headers: {'Referer'=>'http://www.example.com'}).to_return(body: "abc")

        c = Curl::Easy.new
        c.url = "http://www.example.com"
        c.headers = ["Referer: http://www.example.com"]
        c.http(:GET)
        expect(c.body).to eq("abc")
        expect(c.headers).to eq(["Referer: http://www.example.com"])
      end

      describe 'match request body' do
        it 'for post' do
          stub_request(:post, "www.example.com").with(body: 'foo=nhe').to_return(body: "abc")

          response = Curl.post("http://www.example.com", {foo: :nhe})
          expect(response.body_str).to eq("abc")
        end

        it 'for patch' do
          stub_request(:patch, "www.example.com").with(body: 'foo=nhe').to_return(body: "abc")

          response = Curl.patch("http://www.example.com", {foo: :nhe})
          expect(response.body_str).to eq("abc")
        end

        it 'for put' do
          stub_request(:put, "www.example.com").with(body: 'foo=nhe').to_return(body: "abc")

          response = Curl.put("http://www.example.com", {foo: :nhe})
          expect(response.body_str).to eq("abc")
        end
      end
    end

    describe "using #http_* methods for requests" do
      it_should_behave_like "Curb"
      include CurbSpecHelper::NamedHttp

      it "should reset @webmock_method after each call" do
        stub_request(:post, "www.example.com").with(body: "01234")
        c = Curl::Easy.new
        c.url = "http://www.example.com"
        c.post_body = "01234"
        c.http_post
        expect {
          c.perform
        }.to raise_error(WebMock::NetConnectNotAllowedError, %r(Real HTTP connections are disabled. Unregistered request: GET http://www.example.com))
      end

      it "should not record the body of an earlier request on the same object" do
        stub_request(:post, "www.example.com")
        c = Curl::Easy.new("http://www.example.com")
        c.http_post("01234")
        c.reset
        c.url = "http://www.example.com"
        c.http(:POST)
        expect(a_request(:post, "www.example.com").with(body: "01234")).to have_been_made.once
      end

      it "should work with blank arguments for post" do
        stub_request(:post, "www.example.com").with(body: "01234")
        c = Curl::Easy.new
        c.url = "http://www.example.com"
        c.post_body = "01234"
        c.http_post
        expect(c.response_code).to eq(200)
      end

      it "should work with several body arguments for post using the class method" do
        stub_request(:post, "www.example.com").with(body: {user: {first_name: 'Bartosz', last_name: 'Blimke'}})
        c = Curl::Easy.http_post "http://www.example.com", 'user[first_name]=Bartosz', 'user[last_name]=Blimke'
        expect(c.response_code).to eq(200)
      end

      it "should work with blank arguments for put" do
        stub_request(:put, "www.example.com").with(body: "01234")
        c = Curl::Easy.new
        c.url = "http://www.example.com"
        c.put_data = "01234"
        c.http_put
        expect(c.response_code).to eq(200)
      end

      describe "when doing PATCHes" do
        before do
          skip "this curb version has no http_patch" unless Curl::Easy.method_defined?(:http_patch)
        end

        it "should stub them" do
          stub_request(:patch, "www.example.com").with(body: "01234")
          c = Curl::Easy.new("http://www.example.com")
          c.http_patch("01234")
          expect(c.response_code).to eq(200)
        end

        it "should work with blank arguments" do
          stub_request(:patch, "www.example.com").with(body: "01234")
          c = Curl::Easy.new("http://www.example.com")
          c.post_body = "01234"
          c.http_patch
          expect(c.response_code).to eq(200)
        end

        it "should work with several body arguments using the class method" do
          stub_request(:patch, "www.example.com").with(body: "a=1&b=2")
          c = Curl::Easy.http_patch("http://www.example.com", "a=1", "b=2")
          expect(c.response_code).to eq(200)
        end
      end

      it "should work with multiple arguments for post" do
        data = { name: "john", address: "111 example ave" }

        stub_request(:post, "www.example.com").with(body: data)
        c = Curl::Easy.new
        c.url = "http://www.example.com"
        c.http_post Curl::PostField.content('name', data[:name]),  Curl::PostField.content('address', data[:address])

        expect(c.response_code).to eq(200)
      end

    end

    describe "using #perform for requests" do
      it_should_behave_like "Curb"
      include CurbSpecHelper::Perform
    end

    describe "using Curl::Multi for requests" do
      it_should_behave_like "Curb"
      include CurbSpecHelper::Multi
    end

    describe "using .http_* methods for requests" do
      it_should_behave_like "Curb"
      include CurbSpecHelper::ClassNamedHttp
    end

    describe "using .perform for requests" do
      it_should_behave_like "Curb"
      include CurbSpecHelper::ClassPerform
    end

    describe "using #reset" do
      before do
        @curl = Curl::Easy.new
        @curl.url = "http://example.com"
        stub_request(:any, "example.com").
          to_return(body: "abc",
                    headers: { "Content-Type" => "application/json" })
        @curl.http_get
      end

      it "should clear all memoized response fields" do
        @curl.reset
        expect(@curl).to have_attributes(
          body_str: nil,
          content_type: nil,
          header_str: nil,
          last_effective_url: nil,
          response_code: 0,
        )
      end

      it "should drop the callbacks, as curb does" do
        events = []
        %w[success failure missing redirect complete progress debug body header].each do |name|
          @curl.public_send("on_#{name}") { |*| events << name }
        end
        @curl.http_get
        expect(events).to include("complete", "success", "body")

        events.clear
        @curl.reset
        @curl.url = "http://example.com"
        @curl.http_get
        expect(events).to be_empty
        expect(@curl.body_str).to eq("abc")
      end
    end
  end

  describe WebMock::HttpLibAdapters::CurbAdapter do
    let(:header_tpl) { "HTTP/_VERSION_ 500 BROKEN\r\nX-anyheader: anyvalue" }

    describe '.parse_header_string' do
      %w[1.0 1.1 2].each do |http_v|
        it "returns correct status from HTTP/#{http_v}" do
          input = header_tpl.sub("_VERSION_", http_v)
          expect(described_class.parse_header_string(input)[0]).to eq("BROKEN")
        end
      end

      it "returns correct single line of header (HTTP version known)" do
        input = header_tpl.sub("_VERSION_", "1.1")
        expect(described_class.parse_header_string(input)[1]).to match(Hash["X-anyheader", "anyvalue"])
      end

      it "returns correct status from HTTP/2 without reason phrase" do
        input = "HTTP/2 500\r\nX-anyheader: anyvalue"
        expect(described_class.parse_header_string(input)[0]).to eq("")
      end

      it "returns incorrect headers (HTTP Version unknown)" do
        input = header_tpl.sub("_VERSION_", "X.Y")
        expect(described_class.parse_header_string(input)[1]).to_not match(Hash["X-anyheader", "anyvalue"])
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
      curl = Curl::Easy.new("http://www.example.com/")
      curl.proxy_url = "10.0.0.1:3128"
      curl.perform
      assert_requested(:get, url, proxy: {host: "10.0.0.1", port: "3128"})
    end

    it "should match request with correct proxy" do
      stub_request(:get, "www.example.com").with(
        proxy: {"host" => "proxy.example.com", "port" => 8080}
      ).to_return(body: "proxied")

      curl = Curl::Easy.new("http://www.example.com/")
      curl.proxy_url = "http://proxy.example.com:8080"
      curl.http_get
      expect(curl.body_str).to eq("proxied")
    end

    it "should not match request with wrong proxy" do
      stub_request(:get, "www.example.com").with(
        proxy: {"host" => "other-proxy.example.com", "port" => 8080}
      )

      curl = Curl::Easy.new("http://www.example.com/")
      curl.proxy_url = "http://proxy.example.com:8080"
      expect {
        curl.http_get
      }.to raise_error(WebMock::NetConnectNotAllowedError)
    end

    it "should match request without proxy when proxy pattern is nil" do
      stub_request(:get, "www.example.com").with(proxy: nil).to_return(body: "direct")

      curl = Curl::Easy.new("http://www.example.com/")
      curl.http_get
      expect(curl.body_str).to eq("direct")
    end

    it "should match request with proxy when no proxy pattern is specified" do
      stub_request(:get, "www.example.com").to_return(body: "any")

      curl = Curl::Easy.new("http://www.example.com/")
      curl.proxy_url = "http://proxy.example.com:8080"
      curl.http_get
      expect(curl.body_str).to eq("any")
    end
  end
end
