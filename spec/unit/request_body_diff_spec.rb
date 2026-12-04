require 'spec_helper'

RSpec.describe WebMock::RequestBodyDiff do
  subject { WebMock::RequestBodyDiff.new(request_signature, request_stub) }

  let(:uri) { "http://example.com" }
  let(:method) { "GET" }

  let(:request_stub) { WebMock::RequestStub.new(method, uri) }
  let(:request_signature) { WebMock::RequestSignature.new(method, uri) }

  let(:request_stub_body) { { "key" => "value"} }
  let(:request_signature_body) { {"key" => "different value"}.to_json }

  let(:request_pattern) {
    WebMock::RequestPattern.new(
      method, uri, {body: request_stub_body}
    )
  }

  before :each do
    request_stub.request_pattern = request_pattern
    request_signature.headers = {"Content-Type" => "application/json"}
    request_signature.body = request_signature_body
  end

  describe "a multiline text diff" do
    let(:request_stub_body) { "one\ntwo\nthree\n" }
    let(:request_signature_body) { "one\nthree\nfour\n" }

    before { request_signature.headers = {"Content-Type" => "text/plain"} }

    it "shows a removed line and an added line in document order" do
      expect(subject.formatted).to match(/@@ -2 \+1(?:,0)? @@\n-two\n@@ -3(?:,0)? \+3 @@\n\+four\n\z/)
    end

    it "skips a binary content type even when the bytes look like text" do
      request_signature.headers = {"Content-Type" => "application/octet-stream"}
      expect(subject.formatted).to be_nil
    end

    it "skips invalid text and terminal control characters" do
      ["one\n\xff".b, "one\n\e[31mred"].each do |body|
        request_signature.body = body
        expect(subject.formatted).to be_nil
      end
    end

    it "omits a large diff, of other lines or of the same lines repeated" do
      [(1..100).to_a.join("\n"), request_stub_body * 5].each do |body|
        request_signature.body = body
        expect(subject.formatted).to be_nil
      end
    end
  end

  describe "#formatted_for_expectation" do
    it "does not start Hashdiff for a large nested array" do
      request_stub.with(body: {list: (401..800).to_a})
      request_signature.body = {list: (1..400).to_a}.to_json
      expect(Hashdiff).not_to receive(:diff)
      expect(subject.formatted_for_expectation).to be_nil
    end

    it "leaves wildcard bodies and matcher values to the usual request history" do
      request_signature.body = '{"id":7,"qty":13}'
      [{}, {id: 1..9, qty: 12}, {id: hash_including({})}].each do |body|
        request_stub.with(body: body)
        expect(subject.formatted_for_expectation).to be_nil
      end
    end

    it "only reports numeric differences that would make a Ruby body pattern fail" do
      request_stub.with(body: {amount: 1})
      request_signature.body = '{"amount":1.0}'
      expect(subject.formatted_for_expectation).to be_nil

      request_stub.with(body: {amount: 1, total: 3})
      request_signature.body = '{"amount":1.0,"total":4}'
      expect(subject.formatted_for_expectation).to include('["~", "total", 4, 3]')
      expect(subject.formatted_for_expectation).not_to include("amount")
    end

    it "diffs a top-level JSON array supplied as a Ruby array" do
      request_stub.with(body: [1, 2])
      request_signature.body = "[1,3]"
      expect(subject.formatted_for_expectation).to include('["-", "[1]", 3]', '["+", "[1]", 2]')
    end

    it "keeps the original bodies when a dotted key would be ambiguous" do
      request_stub.with(body: {"user.id" => 1, "user" => {"id" => 1}})
      request_signature.body = '{"user.id":2,"user":{"id":1}}'
      expect(subject.formatted_for_expectation).to be_nil
    end
  end

  describe "#body_diff" do
    context "request signature body that WebMock reads as JSON for matching" do
      it "diffs a body with duplicate keys, without a warning" do
        request_signature.body = '{"key":"first","key":"different value"}'
        expect { expect(subject.body_diff).to eq([["~", "key", "different value", "value"]]) }.not_to output.to_stderr
      end

      it "diffs a body that starts with a byte order mark" do
        request_signature.body = "\uFEFF" + request_signature_body
        expect(subject.body_diff).to eq([["~", "key", "different value", "value"]])
      end
    end

    context "request signature is unparseable json" do
      let(:request_signature_body) { "youcan'tparsethis!" }

      it "returns an empty hash" do
        expect(subject.body_diff).to eq({})
      end
    end

    context "request stub body as unparseable json" do
      let(:request_stub_body) { "youcan'tparsethis!" }

      it "returns an empty hash" do
        expect(subject.body_diff).to eq({})
      end
    end

    context "request stub body pattern is hash" do
      let(:request_stub_body) { { "key" => "value"} }

      it "generates a diff" do
        expect(subject.body_diff).to eq(
          [["~", "key", "different value", "value"]]
        )
      end
    end

    context "request stub body pattern has a value that matches with ===" do
      let(:request_stub_body) { { "email" => /@/, "name" => "John", "tags" => [/a/] } }
      let(:request_signature_body) { {"email" => "a@b.c", "name" => "Jane", "tags" => ["abc"]}.to_json }

      it "leaves out the values the pattern matches" do
        expect(subject.body_diff).to eq(
          [["~", "name", "Jane", "John"]]
        )
      end
    end

    context "request stub body pattern has a lambda" do
      let(:request_stub_body) { { "id" => ->(_id) { raise "the diff ran the lambda" } } }
      let(:request_signature_body) { {"id" => "abc"}.to_json }

      it "doesn't call it" do
        expect(subject.body_diff.map(&:first)).to eq(["~"])
      end
    end

    context "request stub body pattern has a matcher of its own" do
      # An RSpec expectation failure isn't a StandardError.
      let(:matcher) do
        Object.new.tap do |m|
          m.define_singleton_method(:===) { |_value| raise RSpec::Expectations::ExpectationNotMetError, "the diff ran the matcher" }
        end
      end
      let(:request_stub_body) { { "id" => matcher } }
      let(:request_signature_body) { {"id" => "abc"}.to_json }

      it "doesn't run it" do
        expect(subject.body_diff.map(&:first)).to eq(["~"])
      end
    end

    context "request stub body pattern has a key with a null value" do
      let(:request_stub_body) { { "middle" => nil } }
      let(:request_signature_body) { {"extra" => nil}.to_json }

      it "shows the missing and the unexpected key" do
        expect(subject.body_diff.map { |change, key, *| [change, key] }).to contain_exactly(["-", "extra"], ["+", "middle"])
      end
    end

    context "request stub body pattern has a regexp in an encoding incompatible with the request's value" do
      let(:request_stub_body) { { "name" => Regexp.new("\xFF".b) } }
      let(:request_signature_body) { {"name" => "caf\u00E9"}.to_json }

      it "shows the value as a difference" do
        expect(subject.body_diff.map(&:first)).to eq(["~"])
      end
    end

    context "request stub body pattern has a regexp that does not match" do
      let(:request_stub_body) { { "email" => /@/ } }
      let(:request_signature_body) { {"email" => "nope"}.to_json }

      it "generates a diff" do
        expect(subject.body_diff).to eq(
          [["~", "email", "nope", /@/]]
        )
      end
    end

    context "request signature has a +json content type" do
      before :each do
        request_signature.headers = {"Content-Type" => "application/vnd.api+json"}
      end

      it "generates a diff" do
        expect(subject.body_diff).to eq(
          [["~", "key", "different value", "value"]]
        )
      end
    end

    context "request signature doesn't have json headers" do
      before :each do
        request_signature.headers = {"Content-Type" => "application/xml"}
      end

      it "returns an empty hash" do
        expect(subject.body_diff).to eq({})
      end
    end

    context "request stub body pattern is a string" do
      let(:request_stub_body) { { "key" => "value"}.to_json }

      it "generates a diff" do
        expect(subject.body_diff).to eq(
          [["~", "key", "different value", "value"]]
        )
      end
    end

    context "stub request has no request pattern" do
      let(:request_signature_body) { nil }

      it "returns an empty hash" do
        expect(subject.body_diff).to eq({})
      end
    end

    context "stub request has no body pattern" do
      let(:request_stub_body) { nil }

      it "returns an empty hash" do
        expect(subject.body_diff).to eq({})
      end
    end
  end
end
