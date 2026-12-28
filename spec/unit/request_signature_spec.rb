require 'spec_helper'

describe WebMock::RequestSignature do

  describe "initialization" do

    it "assign the uri to be the normalized uri" do
      expect(WebMock::Util::URI).to receive(:normalize_uri).and_return("www.example.kom")
      signature = WebMock::RequestSignature.new(:get, "www.example.com")
      expect(signature.uri).to eq("www.example.kom")
    end

    it "assigns the uri without normalization if uri is already a URI" do
      expect(WebMock::Util::URI).not_to receive(:normalize_uri)
      uri = Addressable::URI.parse("www.example.com")
      signature = WebMock::RequestSignature.new(:get, uri)
      expect(signature.uri).to eq(uri)
    end

    it "drops the fragment from an Addressable URI without mutating it" do
      uri = Addressable::URI.parse("http://www.example.com/foo#section")
      signature = WebMock::RequestSignature.new(:get, uri)
      expect(signature.uri.to_s).to eq("http://www.example.com/foo")
      expect(uri.fragment).to eq("section")
    end

    it "assigns normalized headers" do
      allow(WebMock::Util::Headers).to receive(:normalize_headers).with({'A' => 'a'}.freeze).and_return('B' => 'b')
      expect(
        WebMock::RequestSignature.new(:get, "www.example.com", headers: {'A' => 'a'}).headers
      ).to eq({'B' => 'b'})
    end

    it "assign the body" do
      expect(WebMock::RequestSignature.new(:get, "www.example.com", body: "abc").body).to eq("abc")
    end

    it "keeps its own copy of the explicitly configured proxy" do
      host = +"Proxy.Example"
      raw = {host: host, port: "3128"}
      signature = WebMock::RequestSignature.new(:get, "www.example.com", proxy: raw)
      host.replace("other.example")
      expect(signature.proxy).to eq({"host" => "proxy.example", "port" => 3128})
      expect(signature.to_s).to include("with proxy", "proxy.example")
    end

    it "symbolizes and downcases the method" do
      expect(WebMock::RequestSignature.new('GET', "www.example.com", body: "abc").method).to eq(:get)
    end

    it "symbolizes and downcases a method assigned later" do
      signature = WebMock::RequestSignature.new(:get, "www.example.com")
      signature.method = 'POST'
      expect(signature.method).to eq(:post)
    end

    it "raises for a nil method" do
      expect { WebMock::RequestSignature.new(nil, "www.example.com") }.to raise_error(NoMethodError)
    end
  end

  describe "#dup" do
    it "is equal to the original but shares no mutable state with it" do
      original = WebMock::RequestSignature.new(:post, "www.example.com/a?b=c", body: "abc", headers: {'A' => 'a', 'B' => ['b', 'c']})
      description = original.to_s
      copy = original.dup
      expect(copy).to eq(original)
      copy.body << "d"
      copy.headers['A'] << "x"
      copy.headers['B'].first << "x"
      copy.uri.path = "/other"
      expect(original.to_s).to eq(description)
    end
  end

  describe "#to_s" do
    it "describes itself" do
      expect(WebMock::RequestSignature.new(:get, "www.example.com",
        body: "abc", headers: {'A' => 'a', 'B' => 'b'}).to_s).to eq(
      "GET http://www.example.com/ with body 'abc' with headers {'A'=>'a', 'B'=>'b'}"
      )
    end

    it "describes a binary body next to a UTF-8 header, and a UTF-16 body" do
      binary = WebMock::RequestSignature.new(:post, "www.example.com", body: "\xFF\xFE".b, headers: {"X-Name" => "zażółć"})
      utf16 = WebMock::RequestSignature.new(:post, "www.example.com", body: "hi".encode("UTF-16LE"))

      expect(binary.to_s).to eq("POST http://www.example.com/ with body '\\xFF\\xFE' with headers {'X-Name'=>'zażółć'}")
      expect(utf16.to_s).to eq("POST http://www.example.com/ with body 'hi'")
    end
  end

  it "distinguishes different headers with the same printable representation" do
    first = WebMock::RequestSignature.new(:get, "www.example.com", headers: {"A" => "x', 'B'=>'y"})
    second = WebMock::RequestSignature.new(:get, "www.example.com", headers: {"A" => "x", "B" => "y"})
    expect(first.to_s).to eq(second.to_s)
    expect({first => 1, second => 2}.size).to eq(2)
  end

  describe "#hash" do
    it "reporst same hash for two signatures with the same values" do
      signature1 = WebMock::RequestSignature.new(:get, "www.example.com",
        body: "abc", headers: {'A' => 'a', 'B' => 'b'})
      signature2 = WebMock::RequestSignature.new(:get, "www.example.com",
        body: "abc", headers: {'A' => 'a', 'B' => 'b'})
      expect(signature1.hash).to eq(signature2.hash)
    end

    it "reports different hash for two signatures with different method" do
      signature1 = WebMock::RequestSignature.new(:get, "www.example.com")
      signature2 = WebMock::RequestSignature.new(:put, "www.example.com")
      expect(signature1.hash).not_to eq(signature2.hash)
    end

    it "reports different hash for two signatures with different uri" do
      signature1 = WebMock::RequestSignature.new(:get, "www.example.com")
      signature2 = WebMock::RequestSignature.new(:get, "www.example.org")
      expect(signature1.hash).not_to eq(signature2.hash)
    end

    it "reports different hash for two signatures with different body" do
      signature1 = WebMock::RequestSignature.new(:get, "www.example.com", body: "abc")
      signature2 = WebMock::RequestSignature.new(:get, "www.example.com", body: "def")
      expect(signature1.hash).not_to eq(signature2.hash)
    end

    it "reports different hash for two signatures with different headers" do
      signature1 = WebMock::RequestSignature.new(:get, "www.example.com",
        headers: {'A' => 'a'})
      signature2 = WebMock::RequestSignature.new(:get, "www.example.com",
        headers: {'A' => 'A'})
      expect(signature1.hash).not_to eq(signature2.hash)
    end

    it "reports different hash for two signatures with different proxy" do
      signature1 = WebMock::RequestSignature.new(:get, "www.example.com",
        proxy: {"host" => "proxy1.example.com", "port" => 8080})
      signature2 = WebMock::RequestSignature.new(:get, "www.example.com",
        proxy: {"host" => "proxy2.example.com", "port" => 8080})
      expect(signature1.hash).not_to eq(signature2.hash)
    end

    it "reports same hash for two signatures with same proxy" do
      proxy = {"host" => "proxy.example.com", "port" => 8080}
      signature1 = WebMock::RequestSignature.new(:get, "www.example.com", proxy: proxy)
      signature2 = WebMock::RequestSignature.new(:get, "www.example.com", proxy: proxy)
      expect(signature1.hash).to eq(signature2.hash)
    end
  end

  [:==, :eql?].each do |method|
    describe method do
      it "is true for two signatures with the same values" do
        signature1 = WebMock::RequestSignature.new(:get, "www.example.com",
          body: "abc", headers: {'A' => 'a', 'B' => 'b'})
        signature2 = WebMock::RequestSignature.new(:get, "www.example.com",
          body: "abc", headers: {'A' => 'a', 'B' => 'b'})

        expect(signature1.send(method, signature2)).to be_truthy
      end

      it "is false for two signatures with different method" do
        signature1 = WebMock::RequestSignature.new(:get, "www.example.com")
        signature2 = WebMock::RequestSignature.new(:put, "www.example.com")
        expect(signature1.send(method, signature2)).to be_falsey
      end

      it "is false for two signatures with different uri" do
        signature1 = WebMock::RequestSignature.new(:get, "www.example.com")
        signature2 = WebMock::RequestSignature.new(:get, "www.example.org")
        expect(signature1.send(method, signature2)).to be_falsey
      end

      it "is false for two signatures with different body" do
        signature1 = WebMock::RequestSignature.new(:get, "www.example.com", body: "abc")
        signature2 = WebMock::RequestSignature.new(:get, "www.example.com", body: "def")
        expect(signature1.send(method, signature2)).to be_falsey
      end

      it "is false for two signatures with different headers" do
        signature1 = WebMock::RequestSignature.new(:get, "www.example.com",
          headers: {'A' => 'a'})
        signature2 = WebMock::RequestSignature.new(:get, "www.example.com",
          headers: {'A' => 'A'})
        expect(signature1.send(method, signature2)).to be_falsey
      end
    end
  end

  subject { WebMock::RequestSignature.new(:get, "www.example.com") }

  describe "#content_type" do
    it "returns the Content-Type header" do
      subject.headers = { "Content-Type" => "application/json" }
      expect(subject.content_type).to eq("application/json")
    end

    it "returns the first value when Content-Type is given more than once" do
      subject.headers = { "Content-Type" => ["application/json", "application/json"] }
      expect(subject.content_type).to eq("application/json")
    end

    it "returns nil when no content type header is present" do
      subject.headers = { "Some-Header" => "some-value" }
      expect(subject.content_type).to be_nil
    end

    it "returns nil when no headers are set" do
      subject.headers = nil
      expect(subject.content_type).to be_nil
    end
  end

  describe "#url_encoded?" do
    it "returns true if the headers are urlencoded" do
      subject.headers = { "Content-Type" => "application/x-www-form-urlencoded" }
      expect(subject.url_encoded?).to be true
    end

    it "returns true if the headers are urlencoded with a specified charset" do
      subject.headers = { "Content-Type" => "application/x-www-form-urlencoded; charset=UTF-8" }
      expect(subject.url_encoded?).to be true
    end

    it "returns true if urlencoded Content-Type is given more than once" do
      subject.headers = { "Content-Type" => ["application/x-www-form-urlencoded", "application/x-www-form-urlencoded"] }
      expect(subject.url_encoded?).to be true
    end

    it "ignores the case of the content type" do
      subject.headers = { "Content-Type" => "Application/X-WWW-Form-Urlencoded" }
      expect(subject.url_encoded?).to be true
    end

    it "returns false if the headers are NOT urlencoded" do
      subject.headers = { "Content-Type" => "application/made-up-format" }
      expect(subject.url_encoded?).to be false
    end

    it "returns false when no content type header is present" do
      subject.headers = { "Some-Header" => "some-value" }
      expect(subject.url_encoded?).to be false
    end

    it "returns false when no headers are set" do
      subject.headers = nil
      expect(subject.url_encoded?).to be false
    end
  end

  describe "#json_headers?" do
    it "returns true if the headers are json" do
      subject.headers = { "Content-Type" => "application/json" }
      expect(subject.json_headers?).to be true
    end

    it "returns true if the headers are json with a specified charset" do
      subject.headers = { "Content-Type" => "application/json; charset=UTF-8" }
      expect(subject.json_headers?).to be true
    end

    it "returns true if json Content-Type is given more than once" do
      subject.headers = { "Content-Type" => ["application/json", "application/json"] }
      expect(subject.json_headers?).to be true
    end

    it "returns true for a content type with a +json suffix" do
      subject.headers = { "Content-Type" => "application/vnd.api+json" }
      expect(subject.json_headers?).to be true
    end

    it "returns true for a +json content type with parameters" do
      subject.headers = { "Content-Type" => "application/problem+json; charset=utf-8" }
      expect(subject.json_headers?).to be true
    end

    it "returns true for text/json" do
      subject.headers = { "Content-Type" => "text/json" }
      expect(subject.json_headers?).to be true
    end

    it "returns true for JavaScript content types, which are matched as JSON" do
      ["application/javascript", "text/javascript"].each do |content_type|
        subject.headers = { "Content-Type" => content_type }
        expect(subject.json_headers?).to be true
      end
    end

    it "ignores the case of the content type" do
      subject.headers = { "Content-Type" => "Application/JSON" }
      expect(subject.json_headers?).to be true
    end

    it "returns false for a sequence of JSON texts" do
      subject.headers = { "Content-Type" => "application/json-seq" }
      expect(subject.json_headers?).to be false
    end

    it "returns false if the headers are NOT json" do
      subject.headers = { "Content-Type" => "application/made-up-format" }
      expect(subject.json_headers?).to be false
    end

    it "returns false when no content type header is present" do
      subject.headers = { "Some-Header" => "some-value" }
      expect(subject.json_headers?).to be false
    end

    it "returns false when no headers are set" do
      subject.headers = nil
      expect(subject.json_headers?).to be false
    end
  end
end
