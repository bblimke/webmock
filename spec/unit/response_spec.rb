require 'spec_helper'

describe WebMock::ResponseFactory do

  describe "response_for" do

    it "should create response with options passed as arguments" do
      options = {body: "abc", headers: {a: :b}}
      expect(WebMock::Response).to receive(:new).with(options).and_return(@response = double(WebMock::Response))
      expect(WebMock::ResponseFactory.response_for(options)).to eq(@response)
    end


    it "should create dynamic response for argument responding to call" do
      callable = double(call: {body: "abc"})
      expect(WebMock::DynamicResponse).to receive(:new).with(callable).and_return(@response = double(WebMock::Response))
      expect(WebMock::ResponseFactory.response_for(callable)).to eq(@response)
    end

  end

end

describe WebMock::Response do
  before(:each) do
    @response = WebMock::Response.new(headers: {'A' => 'a'})
  end

  it "should raise an error when initialized with unknown option" do
    expect { WebMock::Response.new(foo: "bar") }.to raise_error('Unknown key: "foo". Valid keys are: "headers", "status", "body", "body_chunks", "exception", "should_timeout"')
  end

  it "should report normalized headers" do
    allow(WebMock::Util::Headers).to receive(:normalize_headers).with({'A' => 'a'}.freeze).and_return('B' => 'b')
    @response = WebMock::Response.new(headers: {'A' => 'a'})
    expect(@response.headers).to eq({'B' => 'b'})
  end

  it "normalizes header names and sorts repeated values" do
    @response = WebMock::Response.new(headers: {'content-type' => :json, 'accept' => ['b', 'a']})
    expect(@response.headers).to eq('Content-Type' => 'json', 'Accept' => ['a', 'b'])
  end

  it "passes normalize_headers the headers alone, as a test suite that replaces it expects" do
    allow(WebMock::Util::Headers).to receive(:normalize_headers, &->(headers) { headers })
    response = WebMock::Response.new(headers: {'x-custom' => '1', 'set-cookie' => ['b=2', 'a=1']})
    expect(response.headers).to eq('x-custom' => '1', 'set-cookie' => ['b=2', 'a=1'])
  end

  it "keeps Set-Cookie values in the given order" do
    response = WebMock::Response.new(headers: {'set-cookie' => ['sid=old; Max-Age=0', 'sid=new']})
    expect(response.headers).to eq('Set-Cookie' => ['sid=old; Max-Age=0', 'sid=new'])
  end

  it "lets an empty Transfer-Encoding override clear the fixture's encodings" do
    headers = {'Transfer-Encoding' => ['gzip', 'chunked']}
    response = WebMock::Response.new(headers: headers.merge(transfer_encoding: []))
    expect(response.headers).to eq('Transfer-Encoding' => [])
  end

  it "lets an empty Set-Cookie override clear the fixture's cookies" do
    headers = {'Set-Cookie' => ['a=1', 'b=2']}
    response = WebMock::Response.new(headers: headers.merge(set_cookie: []))
    expect(response.headers).to eq('Set-Cookie' => [])
  end

  describe "status" do
    it "should have 200 code and empty message by default" do
      expect(@response.status).to eq([200, ""])
    end

    it "should return assigned status" do
      @response = WebMock::Response.new(status: 500)
      expect(@response.status).to eq([500, ""])
    end

    it "should return assigned message" do
      @response = WebMock::Response.new(status: [500, "Internal Server Error"])
      expect(@response.status).to eq([500, "Internal Server Error"])
    end

    it "converts a code given as a string of digits" do
      expect(WebMock::Response.new(status: "201").status).to eq([201, ""])
    end

    it "converts a code returned by a lambda after evaluating it" do
      response = WebMock::Response.new(status: ->(_request) { "202" })
      expect(response.evaluate(WebMock::RequestSignature.new(:get, "www.example.com")).status).to eq([202, ""])
    end

    it "keeps a code and reason pair as given, without a warning" do
      [["404", "Not Found"], [404], [404, nil], [404, :not_found]].each do |status|
        expect { expect(WebMock::Response.new(status: status).status).to eq(status) }.not_to output.to_stderr
      end
    end

    it "warns once about a status that isn't a number" do
      expect { WebMock::Response.new(status: :webmock_spec_status) }.to output(
        /WebMock deprecation warning: status :webmock_spec_status is not an HTTP status code.*Rack::Utils\.status_code\(:webmock_spec_status\).*A future major version of WebMock will raise ArgumentError/
      ).to_stderr
      expect { WebMock::Response.new(status: :webmock_spec_status) }.not_to output.to_stderr
    end

    it "gives the default status for false, as for nil" do
      expect { expect(WebMock::Response.new(status: false).status).to eq([200, ""]) }.not_to output.to_stderr
    end

    it "warns about a float status, without raising" do
      expect { WebMock::Response.new(status: 299.5) }.to output(/status 299\.5 is not an HTTP status code/).to_stderr
    end

    it "keeps other statuses as given, without a warning, as some clients read them" do
      status = [201, "Created"].each
      expect { expect(WebMock::Response.new(status: status).status).to equal(status) }.not_to output.to_stderr
    end
  end

  describe "raising error" do

    it "should raise error if any assigned" do
      @response = WebMock::Response.new(exception: ArgumentError)
      expect {
        @response.raise_error_if_any
      }.to raise_error(ArgumentError, "Exception from WebMock")
    end

    it "should raise error if any assigned as instance" do
      @response = WebMock::Response.new(exception: ArgumentError.new("hello world"))
      expect {
        @response.raise_error_if_any
      }.to raise_error(ArgumentError, "hello world")
    end

    it "should raise error if any assigned as string" do
      @response = WebMock::Response.new(exception: "hello world")
      expect {
        @response.raise_error_if_any
      }.to raise_error("hello world")
    end

    it "should not raise error if no error assigned" do
      @response.raise_error_if_any
    end

  end

  describe "timeout" do

    it "should know if it should timeout" do
      @response = WebMock::Response.new(should_timeout: true)
      expect(@response.should_timeout).to be_truthy
    end

    it "should not timeout by default" do
      @response = WebMock::Response.new
      expect(@response.should_timeout).to be_falsey
    end

  end

  describe "body" do

    it "should return empty body by default" do
      expect(@response.body).to eq('')
    end

    it "should return unfrozen string empty body by default" do
      expect(@response.body).to_not be_frozen
    end

    it "shoud return utf-8 encoded string by default" do
      expect(@response.body.encoding).to eq(Encoding::UTF_8)
    end

    it "should report body if assigned" do
      @response = WebMock::Response.new(body: "abc")
      expect(@response.body).to eq("abc")
    end

    it "should report string even if existing file path was provided" do
      @response = WebMock::Response.new(body: __FILE__)
      expect(@response.body).to eq(__FILE__)
    end

    it "should report content of a IO object if provided" do
      @response = WebMock::Response.new(body: File.new(__FILE__))
      expect(@response.body).to eq(File.read(__FILE__))
    end

    it "should report many times content of a IO object if provided" do
      @response = WebMock::Response.new(body: File.new(__FILE__))
      expect(@response.body).to eq(File.read(__FILE__))
      expect(@response.body).to eq(File.read(__FILE__))
    end

    it "should work with Pathnames" do
      @response = WebMock::Response.new(body: Pathname.new(__FILE__))
      expect(@response.body).to eq(File.read(__FILE__))
    end

    # Users of webmock commonly make the mistake of stubbing the response
    # body to return a hash, to prevent this:
    #
    it "should error if given a non-allowed type: a hash" do
      expect { WebMock::Response.new(body: Hash.new) }.to \
        raise_error(
          WebMock::Response::InvalidBody,
          "must be one of: [Proc, IO, Pathname, String, Array], but you've used a Hash. Please convert it by calling .to_json .to_xml, or otherwise convert it to a string."
        )
    end

    it "should error if given a non-allowed type: something that is not a hash" do
      expect { WebMock::Response.new(body: 123) }.to \
        raise_error(WebMock::Response::InvalidBody,
          "must be one of: [Proc, IO, Pathname, String, Array]. 'Integer' given.")
    end
  end

  describe "body_chunks" do
    it "rejects a response that also declares a body, even a nil body" do
      expect { WebMock::Response.new(body: nil, body_chunks: []) }.to raise_error(ArgumentError, /body and body_chunks/)
    end

    it "requires an array of strings" do
      [nil, "abc", ["abc", 1]].each do |invalid|
        expect { WebMock::Response.new(body_chunks: invalid) }.to raise_error(ArgumentError, /array of strings/)
      end
    end

    it "joins chunks as bytes and keeps the original contents when the caller edits the array" do
      chunks = [+"é", "\xFF".b]
      response = WebMock::Response.new(body_chunks: chunks)
      chunks.first.clear
      chunks.clear
      expect(response.body).to eq("é".b + "\xFF".b)
      expect(response.body.encoding).to eq(Encoding::BINARY)
    end

    it "returns binary bytes for an empty chunk list" do
      expect(WebMock::Response.new(body_chunks: []).body.encoding).to eq(Encoding::BINARY)
    end
  end

  describe "from raw response" do
    it "keeps each Set-Cookie line, in order" do
      first = "z=1; Expires=Wed, 21 Oct 2026 07:28:00 GMT; Path=/"
      second = "a=2; HttpOnly"
      response = WebMock::Response.new(
        "HTTP/1.1 200 OK\r\nSet-Cookie: #{first}\r\nSet-Cookie: #{second}\r\nContent-Length: 0\r\n\r\n")
      expect(response.headers["Set-Cookie"]).to eq([first, second])
    end

    it "keeps a single Set-Cookie line as a string" do
      response = WebMock::Response.new("HTTP/1.1 200 OK\r\nSet-Cookie: a=1\r\nContent-Length: 0\r\n\r\n")
      expect(response.headers["Set-Cookie"]).to eq("a=1")
    end

    it "reads an HTTP/2 status line, as curl writes it" do
      response = WebMock::Response.new("HTTP/2 201 \r\ncontent-type: text/plain\r\ncontent-length: 5\r\n\r\nhello")
      expect(response.status).to eq([201, ""])
      expect(response.headers).to eq("Content-Type" => "text/plain", "Content-Length" => "5")
      expect(response.body).to eq("hello")
    end

    it "reads an HTTP/3 status line, as curl writes it" do
      response = WebMock::Response.new("HTTP/3 404 \r\ncontent-length: 0\r\n\r\n")
      expect(response.status).to eq([404, ""])
      expect(response.headers).to eq("Content-Length" => "0")
      expect(response.body).to eq("")
    end

    it "skips the interim responses that curl writes before the final one" do
      response = WebMock::Response.new(
        "HTTP/1.1 100 Continue\r\n\r\n" \
        "HTTP/1.1 103 Early Hints\r\nLink: </a.css>; rel=preload\r\n\r\n" \
        "HTTP/1.1 201 Created\r\nX-A: b\r\nContent-Length: 2\r\n\r\nhi")
      expect(response.status).to eq([201, "Created"])
      expect(response.headers).to eq("X-A" => "b", "Content-Length" => "2")
      expect(response.body).to eq("hi")
    end

    it "skips an interim response with an HTTP/2 status line" do
      response = WebMock::Response.new("HTTP/2 103 \r\nlink: </a.css>\r\n\r\nHTTP/2 200 \r\ncontent-length: 5\r\n\r\nhello")
      expect(response.status).to eq([200, ""])
      expect(response.headers).to eq("Content-Length" => "5")
      expect(response.body).to eq("hello")
    end

    it "raises for a broken final response after an interim one, as without it" do
      raw = "HTTP/1.1 200 OK\r\nbroken header\r\n\r\n"
      expect { WebMock::Response.new(raw) }.to raise_error(Net::HTTPBadResponse, /wrong header line/)
      expect { WebMock::Response.new("HTTP/1.1 100 Continue\r\n\r\n#{raw}") }.
        to raise_error(Net::HTTPBadResponse, /wrong header line/)
    end

    it "keeps an informational response when no other response follows" do
      expect(WebMock::Response.new("HTTP/1.1 100 Continue\r\n\r\n").status).to eq([100, "Continue"])
      expect(WebMock::Response.new("HTTP/1.1 101 Switching Protocols\r\n\r\nHTTP/1.1 200 OK\r\n\r\n").status).
        to eq([101, "Switching Protocols"])
    end

    it "reads a binary body from a file with an HTTP/2 status line" do
      body = "\x89PNG\r\n\x1A\n\x00\xFF\r\n\r\n".b
      Tempfile.create("response") do |file|
        file.binmode
        file.write("HTTP/2 200 \r\ncontent-type: image/png\r\ncontent-length: #{body.bytesize}\r\n\r\n" + body)
        file.rewind
        response = WebMock::Response.new(file)
        expect(response.status).to eq([200, ""])
        expect(response.body).to eq(body)
        expect(file).to be_closed
      end
    end

    it "leaves it to Net::HTTP to find where the headers end" do
      raw = "HTTP/1.1 200 OK\r\n" \
            "X-First: yes\r\n" \
            " \t\r\n" \
            "X-Last: yes\r\n" \
            "Content-Length: 5\r\n" \
            "\r\n" \
            "hello"
      response = WebMock::Response.new(raw)

      if Gem::Version.new(Net::HTTP::VERSION) >= Gem::Version.new("0.10.0")
        expect(response.headers["X-Last"]).to eq("yes")
        expect(response.body).to eq("hello")
      else
        expect(response.headers["X-Last"]).to be_nil
        expect(response.body).to eq("X-Last: yes\r\nContent-Length: 5\r\n\r\nhello")
      end
    end

    it "returns once the body is read while the IO is still open" do
      IO.pipe do |reader, writer|
        writer.write("HTTP/1.1 200 OK\r\nContent-Length: 5\r\n\r\nhello")
        response = WebMock::Response.new(reader)
        expect(response.body).to eq("hello")
        expect(reader).to be_closed
      end
    end

    describe "when input is a StringIO" do
      before(:each) do
        @io = StringIO.new(File.read(CURL_EXAMPLE_OUTPUT_PATH))
        @response = WebMock::Response.new(@io)
      end

      it "should read status" do
        expect(@response.status).to eq([202, "OK"])
      end

      it "should read headers" do
        expect(@response.headers).to eq(
          "Date"=>"Sat, 23 Jan 2010 01:01:05 GMT",
          "Content-Type"=>"text/html; charset=UTF-8",
          "Content-Length"=>"419",
          "Connection"=>"Keep-Alive",
          "Accept"=>"image/jpeg, image/png"
        )
      end

      it "should read body" do
        expect(@response.body.size).to eq(419)
      end

      it "should close IO" do
        expect(@io).to be_closed
      end
    end

    describe "when input is IO" do
      before(:each) do
        @file = File.new(CURL_EXAMPLE_OUTPUT_PATH)
        @response = WebMock::Response.new(@file)
      end


      it "should read status" do
        expect(@response.status).to eq([202, "OK"])
      end

      it "should read headers" do
        expect(@response.headers).to eq({
                                          "Date"=>"Sat, 23 Jan 2010 01:01:05 GMT",
                                          "Content-Type"=>"text/html; charset=UTF-8",
                                          "Content-Length"=>"419",
                                          "Connection"=>"Keep-Alive",
                                          "Accept"=>"image/jpeg, image/png"
        })
      end

      it "should read body" do
        expect(@response.body.size).to eq(419)
      end

      it "should close IO" do
        expect(@file).to be_closed
      end

    end

    describe "when input is String" do
      before(:each) do
        @input = File.read(CURL_EXAMPLE_OUTPUT_PATH)
        @response = WebMock::Response.new(@input)
      end

      it "should read status" do
        expect(@response.status).to eq([202, "OK"])
      end

      it "should read headers" do
        expect(@response.headers).to eq({
                                          "Date"=>"Sat, 23 Jan 2010 01:01:05 GMT",
                                          "Content-Type"=>"text/html; charset=UTF-8",
                                          "Content-Length"=>"419",
                                          "Connection"=>"Keep-Alive",
                                          "Accept"=>"image/jpeg, image/png"
        })
      end

      it "should read body" do
        expect(@response.body.size).to eq(419)
      end

      it "should work with transfer-encoding set to chunked" do
        @input.gsub!("Content-Length: 419", "Transfer-Encoding: chunked")
        @response = WebMock::Response.new(@input)
        expect(@response.body.size).to eq(419)
      end

    end

    describe "with dynamically evaluated options" do

      before(:each) do
        @request_signature = WebMock::RequestSignature.new(:post, "www.example.com", body: "abc", headers: {'A' => 'a'})
      end

      it "should have evaluated body" do
        @response = WebMock::Response.new(body: lambda {|request| request.body})
        expect(@response.evaluate(@request_signature).body).to eq("abc")
      end

      it "should have evaluated headers" do
        @response = WebMock::Response.new(headers: lambda {|request| request.headers})
        expect(@response.evaluate(@request_signature).headers).to eq({'A' => 'a'})
      end

      it "should have evaluated status" do
        @response = WebMock::Response.new(status: lambda {|request| 302})
        expect(@response.evaluate(@request_signature).status).to eq([302, ""])
      end

      it "should have evaluated exception" do
        @response = WebMock::Response.new(exception: lambda {|request| IOError.new(request.body)})
        expect { @response.evaluate(@request_signature).raise_error_if_any }.to raise_error(IOError, "abc")
      end

      it "should have evaluated exception given as a class or a string" do
        @response = WebMock::Response.new(exception: lambda {|request| IOError})
        expect { @response.evaluate(@request_signature).raise_error_if_any }.to raise_error(IOError, "Exception from WebMock")

        @response = WebMock::Response.new(exception: lambda {|request| "hello"})
        expect { @response.evaluate(@request_signature).raise_error_if_any }.to raise_error(StandardError, "hello")
      end

      it "should not raise if evaluated exception is nil" do
        @response = WebMock::Response.new(body: "abc", exception: lambda {|request| nil})
        expect { @response.evaluate(@request_signature).raise_error_if_any }.not_to raise_error
      end

    end

  end

  describe WebMock::DynamicResponse do

    describe "evaluating response options" do

      it "should evaluate new response with evaluated options" do
        request_signature = WebMock::RequestSignature.new(:post, "www.example.com", body: "abc", headers: {'A' => 'a'})
        response = WebMock::DynamicResponse.new(lambda {|request|
                                                  {
                                                    body: request.body,
                                                    headers: request.headers,
                                                    status: 302
                                                  }
        })
        evaluated_response = response.evaluate(request_signature)
        expect(evaluated_response.body).to eq("abc")
        expect(evaluated_response.headers).to eq({'A' => 'a'})
        expect(evaluated_response.status).to eq([302, ""])
      end

      it "should be equal to static response after evaluation" do
        request_signature = WebMock::RequestSignature.new(:post, "www.example.com", body: "abc")
        response = WebMock::DynamicResponse.new(lambda {|request| {body: request.body}})
        evaluated_response = response.evaluate(request_signature)
        expect(evaluated_response).to eq(WebMock::Response.new(body: "abc"))
      end

      describe "when raw response is evaluated" do
        before(:each) do
          @files = {
            "www.example.com" => File.new(CURL_EXAMPLE_OUTPUT_PATH)
          }
          @request_signature = WebMock::RequestSignature.new(:get, "www.example.com")
        end

        describe "as a file" do
          it "should return response" do
            response = WebMock::DynamicResponse.new(lambda {|request| @files[request.uri.host.to_s] })
            expect(response.evaluate(@request_signature).body.size).to eq(419)
          end
        end

        describe "as a string" do
          it "should return response" do
            response = WebMock::DynamicResponse.new(lambda {|request| @files[request.uri.host.to_s].read })
            expect(response.evaluate(@request_signature).body.size).to eq(419)
          end
        end
      end
    end

  end

end
