require 'spec_helper'

describe WebMock::RequestStub do

  before(:each) do
    @request_stub = WebMock::RequestStub.new(:get, "www.example.com")
  end

  it "should have request pattern with method and uri" do
    expect(@request_stub.request_pattern.to_s).to eq("GET http://www.example.com/")
  end

  it "should have response" do
    expect(@request_stub.response).to be_a(WebMock::Response)
  end

  describe "with" do

    it "should assign body to request pattern" do
      @request_stub.with(body: "abc")
      expect(@request_stub.request_pattern.to_s).to eq(WebMock::RequestPattern.new(:get, "www.example.com", body: "abc").to_s)
    end

    it "should assign normalized headers to request pattern" do
      @request_stub.with(headers: {'A' => 'a'})
      expect(@request_stub.request_pattern.to_s).to eq(
        WebMock::RequestPattern.new(:get, "www.example.com", headers: {'A' => 'a'}).to_s
      )
    end

    it "should assign given block to request profile" do
      @request_stub.with { |req| req.body == "abc" }
      expect(@request_stub.request_pattern.matches?(WebMock::RequestSignature.new(:get, "www.example.com", body: "abc"))).to be_truthy
    end

  end

  describe "to_return" do

    it "should assign response with provided options" do
      @request_stub.to_return(body: "abc", status: 500)
      expect(@request_stub.response.body).to eq("abc")
      expect(@request_stub.response.status).to eq([500, ""])
    end

    it "should assign responses with provided options" do
      @request_stub.to_return([{body: "abc"}, {body: "def"}])
      expect([@request_stub.response.body, @request_stub.response.body]).to eq(["abc", "def"])
    end

    it "should assign a response built by a block" do
      @request_stub.to_return { |_request| {body: "abc", status: 404} }
      response = @request_stub.response.evaluate(nil)
      expect([response.body, response.status]).to eq(["abc", [404, ""]])
    end

    it "should raise if given both responses and a block" do
      expect { @request_stub.to_return(status: 404) { {body: "abc"} } }.
        to raise_error(ArgumentError, "#to_return does not accept both responses and a block")
    end

    it "should raise if given no responses" do
      expect { @request_stub.to_return }.to raise_error(ArgumentError, "#to_return requires at least one response")
    end

    it "should raise if given an empty list" do
      expect { @request_stub.to_return([]) }.to raise_error(ArgumentError, "#to_return requires at least one response")
    end

    it "should raise if given a nil response" do
      expect { @request_stub.to_return(nil) }.to raise_error(ArgumentError, "nil is not a valid response for #to_return")
      expect { @request_stub.to_return({body: "abc"}, nil) }.to raise_error(ArgumentError, "nil is not a valid response for #to_return")
    end

    it "should accept a response that compares equal to nil" do
      response = ->(_request) { {body: "abc"} }
      def response.==(other)
        other.nil? || super
      end
      @request_stub.to_return(response)
      expect(@request_stub.response.evaluate(WebMock::RequestSignature.new(:get, "www.example.com")).body).to eq("abc")
    end

    it "should raise from the and_return alias if given no responses" do
      expect { @request_stub.and_return }.to raise_error(ArgumentError, "#to_return requires at least one response")
    end

  end

  describe "to_return_json" do
    it "points to to_return for a response declared in chunks" do
      expect { @request_stub.to_return_json(body_chunks: ["ab"]) }.to raise_error(ArgumentError, /Use #to_return with body_chunks/)
    end

    it "should raise if a block is given" do
      expect {
        @request_stub.to_return_json(body: "abc", status: 500) { puts "don't call me" }
      }.to raise_error(ArgumentError, '#to_return_json does not support passing a block')
    end

    it "should raise if given no responses" do
      expect { @request_stub.to_return_json }.to raise_error(ArgumentError, "#to_return_json requires at least one response")
    end

    it "should raise if given an empty list" do
      expect { @request_stub.to_return_json([]) }.to raise_error(ArgumentError, "#to_return_json requires at least one response")
    end

    it "should raise if given a nil response" do
      expect { @request_stub.to_return_json(nil) }.to raise_error(ArgumentError, "nil is not a valid response for #to_return_json")
    end

    it "should raise from the and_return_json alias if given no responses" do
      expect { @request_stub.and_return_json }.to raise_error(ArgumentError, "#to_return_json requires at least one response")
    end

    it "should assign responses normally" do
      @request_stub.to_return_json([{body: "abc"}, {body: "def"}])
      expect([@request_stub.response.body, @request_stub.response.body]).to eq(["abc", "def"])
    end

    it "should json-ify a Hash body" do
      @request_stub.to_return_json(body: {abc: "def"}, status: 500)
      expect(@request_stub.response.body).to eq({abc: "def"}.to_json)
      expect(@request_stub.response.status).to eq([500, ""])
    end

    it "should accept string keys" do
      @request_stub.to_return_json('body' => {abc: "def"}, 'headers' => {"A" => "a"}, 'status' => 500)
      expect(@request_stub.response.body).to eq('{"abc":"def"}')
      expect(@request_stub.response.headers).to eq({"A"=>"a", "Content-Type"=>"application/json"})
      expect(@request_stub.response.status).to eq([500, ""])
    end

    it "should json-ify an Array body" do
      @request_stub.to_return_json(body: [{abc: "def" }])
      expect(@request_stub.response.body).to eq('[{"abc":"def"}]')
    end

    it "should json-ify any object responding to `to_json`" do
      record = double("SomeRecord")
      allow(record).to receive_messages(to_json: '{"what":"something"}.')

      @request_stub.to_return_json(body: record)
      expect(@request_stub.response.body).to eq('{"what":"something"}.')
    end

    it "should not over-json-ify a String body" do
      @request_stub.to_return_json(body: '{"abc":"def"}')
      expect(@request_stub.response.body).to eq('{"abc":"def"}')
    end

    it "should evaluate a callable proc or lambda body at the time of response being returned and not at the time of stub declaration" do
      record = double("SomeRecord")
      allow(record).to receive_messages(to_json: '{"what":"something callable"}.')

      @request_stub.to_return_json(body: (->(request) { record }))

      allow(record).to receive_messages(to_json: '{"what":"something else callable"}.')
      expect(@request_stub.response.body.call(double(WebMock::RequestSignature))).to eq('{"what":"something else callable"}.')
    end

    it "should evaluate a callable proc or lambda body, even if it takes no args" do
      record = double("SomeRecord")
      allow(record).to receive_messages(to_json: '{"what":"something callable"}.')

      @request_stub.to_return_json(body: -> { record })

      allow(record).to receive_messages(to_json: '{"what":"something else callable"}.')
      expect(@request_stub.response.body.call(double(WebMock::RequestSignature))).to eq('{"what":"something else callable"}.')
    end

    it "should propagate a missing fixture error at declaration time" do
      path = Pathname.new(File.join(__dir__, 'missing-json-fixture.json'))
      expect {
        @request_stub.to_return_json(body: path)
      }.to raise_error(Errno::ENOENT)
    end

    it "should propagate a missing dynamic fixture error at response time" do
      path = Pathname.new(File.join(__dir__, 'missing-json-fixture.json'))
      @request_stub.to_return_json(body: -> { path })
      expect {
        @request_stub.response.evaluate(WebMock::RequestSignature.new(:get, "www.example.com"))
      }.to raise_error(Errno::ENOENT)
    end

    it "should apply the content_type header" do
      @request_stub.to_return_json(body: {abc: "def"}, status: 500)
      expect(@request_stub.response.headers).to eq({"Content-Type"=>"application/json"})
    end

    it "should preserve existing headers" do
      @request_stub.to_return_json(headers: {"A" => "a"}, body: "")
      expect(@request_stub.response.headers).to eq({"A"=>"a", "Content-Type"=>"application/json"})
    end

    it "should allow callsites to override content_type header" do
      @request_stub.to_return_json(headers: {content_type: 'application/super-special-json'})
      expect(@request_stub.response.headers).to eq({"Content-Type"=>"application/super-special-json"})
    end
  end

  describe "then" do
    it "yields the stub and returns the block's result" do
      result = @request_stub.then do |stub|
        expect(stub).to equal(@request_stub)
        :block_result
      end
      expect(result).to eq(:block_result)
    end

    it "should return stub without any modifications, acting as syntactic sugar" do
      expect(@request_stub.then).to eq(@request_stub)
    end
  end

  describe "response" do

    it "should return responses in a sequence passed as array" do
      @request_stub.to_return([{body: "abc"}, {body: "def"}])
      expect(@request_stub.response.body).to eq("abc")
      expect(@request_stub.response.body).to eq("def")
    end

    it "should repeat returning last response" do
      @request_stub.to_return([{body: "abc"}, {body: "def"}])
      @request_stub.response
      @request_stub.response
      expect(@request_stub.response.body).to eq("def")
    end

    it "should return responses in a sequence passed as comma separated params" do
      @request_stub.to_return({body: "abc"}, {body: "def"})
      expect(@request_stub.response.body).to eq("abc")
      expect(@request_stub.response.body).to eq("def")
    end

    it "should return responses declared in multiple to_return declarations" do
      @request_stub.to_return({body: "abc"}).to_return({body: "def"})
      expect(@request_stub.response.body).to eq("abc")
      expect(@request_stub.response.body).to eq("def")
    end

  end

  describe "to_raise" do

    it "should raise if given no exceptions" do
      expect { @request_stub.to_raise }.to raise_error(ArgumentError, "#to_raise requires at least one exception")
    end

    it "should raise if given an empty list" do
      expect { @request_stub.to_raise([]) }.to raise_error(ArgumentError, "#to_raise requires at least one exception")
    end

    it "should raise if given a nil exception" do
      expect { @request_stub.to_raise(nil) }.to raise_error(ArgumentError, "nil is not a valid exception for #to_raise")
    end

    it "should raise from the and_raise alias if given no exceptions" do
      expect { @request_stub.and_raise }.to raise_error(ArgumentError, "#to_raise requires at least one exception")
    end

    it "should raise if given something that isn't an exception" do
      [false, :timeout, 42, Object, -> { StandardError }].each do |value|
        expect { @request_stub.to_raise(value) }.to raise_error(ArgumentError, "#{value.inspect} is not a valid exception for #to_raise")
      end
    end

    it "should accept exception classes, exceptions and messages" do
      @request_stub.to_raise(ArgumentError, IOError.new("an exception"), "a message")
      expect { @request_stub.response.raise_error_if_any }.to raise_error(ArgumentError, "Exception from WebMock")
      expect { @request_stub.response.raise_error_if_any }.to raise_error(IOError, "an exception")
      expect { @request_stub.response.raise_error_if_any }.to raise_error(StandardError, "a message")
    end

    it "should assign response with exception to be thrown" do
      @request_stub.to_raise(ArgumentError)
      expect {
        @request_stub.response.raise_error_if_any
      }.to raise_error(ArgumentError, "Exception from WebMock")
    end

    it "should assign sequence of responses with response with exception to be thrown" do
      @request_stub.to_return(body: "abc").then.to_raise(ArgumentError)
      expect(@request_stub.response.body).to eq("abc")
      expect {
        @request_stub.response.raise_error_if_any
      }.to raise_error(ArgumentError, "Exception from WebMock")
    end

    it "should assign a list responses to be thrown in a sequence" do
      @request_stub.to_raise(ArgumentError, IndexError)
      expect {
        @request_stub.response.raise_error_if_any
      }.to raise_error(ArgumentError, "Exception from WebMock")
      expect {
        @request_stub.response.raise_error_if_any
      }.to raise_error(IndexError, "Exception from WebMock")
    end

    it "should raise exceptions declared in multiple to_raise declarations" do
       @request_stub.to_raise(ArgumentError).then.to_raise(IndexError)
        expect {
          @request_stub.response.raise_error_if_any
        }.to raise_error(ArgumentError, "Exception from WebMock")
        expect {
          @request_stub.response.raise_error_if_any
        }.to raise_error(IndexError, "Exception from WebMock")
    end

  end

  describe "to_timeout" do

     it "should assign response with timeout" do
       @request_stub.to_timeout
       expect(@request_stub.response.should_timeout).to be_truthy
     end

     it "should assign sequence of responses with response with timeout" do
       @request_stub.to_return(body: "abc").then.to_timeout
       expect(@request_stub.response.body).to eq("abc")
       expect(@request_stub.response.should_timeout).to be_truthy
     end

     it "should allow multiple timeouts to be declared" do
       @request_stub.to_timeout.then.to_timeout.then.to_return(body: "abc")
       expect(@request_stub.response.should_timeout).to be_truthy
       expect(@request_stub.response.should_timeout).to be_truthy
       expect(@request_stub.response.body).to eq("abc")
     end

   end

  describe "to_rack" do

    it "should return the stub, so another response can be declared" do
      app = lambda { |env| [200, {}, ["abc"]] }
      expect(@request_stub.to_rack(app).then.to_timeout).to equal(@request_stub)
      expect(@request_stub.response).to be_a(WebMock::RackResponse)
      expect(@request_stub.response.should_timeout).to be_truthy
    end

  end

  describe "times" do

    it "should give error if declared before any response declaration is declared" do
      expect {
        @request_stub.times(3)
       }.to raise_error("Invalid WebMock stub declaration. times(N) can be declared only after response declaration.")
    end

    it "should repeat returning last declared response declared number of times" do
      @request_stub.to_return({body: "abc"}).times(2).then.to_return({body: "def"})
      expect(@request_stub.response.body).to eq("abc")
      expect(@request_stub.response.body).to eq("abc")
      expect(@request_stub.response.body).to eq("def")
    end

    it "should repeat raising last declared exception declared number of times" do
      @request_stub.to_return({body: "abc"}).times(2).then.to_return({body: "def"})
      expect(@request_stub.response.body).to eq("abc")
      expect(@request_stub.response.body).to eq("abc")
      expect(@request_stub.response.body).to eq("def")
    end

    it "should repeat returning last declared sequence of responses declared number of times" do
      @request_stub.to_return({body: "abc"}, {body: "def"}).times(2).then.to_return({body: "ghj"})
      expect(@request_stub.response.body).to eq("abc")
      expect(@request_stub.response.body).to eq("def")
      expect(@request_stub.response.body).to eq("abc")
      expect(@request_stub.response.body).to eq("def")
      expect(@request_stub.response.body).to eq("ghj")
    end

    it "should return self" do
      expect(@request_stub.to_return({body: "abc"}).times(1)).to eq(@request_stub)
    end

    it "should raise error if argument is not integer" do
      expect {
         @request_stub.to_return({body: "abc"}).times("not number")
      }.to raise_error("times(N) accepts integers >= 1 only")
    end

    it "should raise error if argument is < 1" do
      expect {
        @request_stub.to_return({body: "abc"}).times(0)
      }.to raise_error("times(N) accepts integers >= 1 only")
    end

  end

  describe ".from_request_signature" do
    it "keeps a form body that isn't valid UTF-8 as a string" do
      body = "\xFF\xD8\xFFa=1".b
      signature = WebMock::RequestSignature.new(:post, "www.example.com",
        headers: {content_type: 'application/x-www-form-urlencoded'}, body: body)
      stub = WebMock::RequestStub.from_request_signature(signature)
      expect(stub.request_pattern.body_pattern.pattern).to eq(body)
    end

    it "keeps a form body as a string when the query notation can't parse it" do
      WebMock::Config.instance.query_values_notation = :flat
      body = "tags%5B%5D=a&tags%5B%5D=b"
      signature = WebMock::RequestSignature.new(:post, "www.example.com",
        headers: {content_type: 'application/x-www-form-urlencoded'}, body: body)
      stub = WebMock::RequestStub.from_request_signature(signature)
      expect(stub.request_pattern.body_pattern.pattern).to eq(body)
    ensure
      WebMock::Config.instance.query_values_notation = nil
    end
  end

end
