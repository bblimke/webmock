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
      expect(subject.formatted_for_expectation).to include('total: expected 3, got 4')
      expect(subject.formatted_for_expectation).not_to include("amount")
    end

    it "diffs a top-level JSON array supplied as a Ruby array" do
      request_stub.with(body: [1, 2])
      request_signature.body = "[1,3]"
      expect(subject.formatted_for_expectation).to eq("Body diff:\n  [1]: expected 2, got 3\n")
    end

    it "shows both JSON bodies when their rendered length ties the field diff" do
      fields = "Body diff:\n  a: unexpected field with value \"b\"\n  x: expected \"y\", but the field was missing\n"
      expected = '{"id":"123456789","x":"y"}'
      actual = '{"a":"b","id":"123456789"}'
      request_stub.with(body: expected)
      request_signature.body = actual

      bodies = "Body mismatch:\n  Expected: #{expected}\n  Got:      #{actual}\n"
      expect(bodies.length).to eq(fields.length)
      expect(subject.formatted_for_expectation).to eq(bodies)
    end

    it "shows just the changed fields when the bodies share a long value" do
      order = {"description" => "Monthly subscription renewal", "total" => 10, "quantity" => 1}
      request_stub.with(body: order)
      request_signature.body = order.merge("total" => 20, "quantity" => 2).to_json

      expect(subject.formatted_for_expectation).to eq(
        "Body diff:\n  quantity: expected 1, got 2\n  total: expected 10, got 20\n")
    end

    it "shows a single missing field even when both bodies would take less space" do
      request_stub.with(body: {a: 1})
      request_signature.body = '{}'
      expect(subject.formatted_for_expectation).to include("a: expected 1, but the field was missing")
    end

    it "shows both arrays when intermediate edit positions would point at other items" do
      request_stub.with(body: {items: ["a", "b"]})
      request_signature.body = '{"items":["x","a","y","b","z"]}'
      expect(subject.formatted_for_expectation).to include(
        'items: expected ["a","b"], got ["x","a","y","b","z"]')
    end

    it "names the two original positions of swapped items in a long array" do
      items = (1..20).map { |i| {"sku" => "SKU-#{i}", "qty" => 1} }
      sent = items.dup
      sent[3], sent[5] = sent[5], sent[3]
      request_stub.with(body: {items: items})
      request_signature.body = {items: sent}.to_json

      message = <<~DIFF
        Body diff:
          items[3]: expected {"qty":1,"sku":"SKU-4"}, got {"qty":1,"sku":"SKU-6"}
          items[5]: expected {"qty":1,"sku":"SKU-6"}, got {"qty":1,"sku":"SKU-4"}
      DIFF
      expect(subject.formatted_for_expectation).to eq(message)
      expect(subject.formatted).to eq(message)
    end

    it "shows both arrays when that is shorter than listing the swapped positions" do
      request_stub.with(body: {items: [1, 2]})
      request_signature.body = '{"items":[2,1]}'
      expect(subject.formatted_for_expectation).to eq("Body diff:\n  items: expected [1,2], got [2,1]\n")
    end

    it "shows both arrays when that is shorter than listing the replaced items" do
      request_stub.with(body: {items: [1, 2, 3]})
      request_signature.body = '{"items":[7,8,9]}'
      expect(subject.formatted_for_expectation).to eq("Body diff:\n  items: expected [1,2,3], got [7,8,9]\n")
    end

    it "lists replaced items in a long array in order" do
      items = (1..20).map { |i| "SKU-#{i}" }
      sent = items.dup
      sent[3], sent[4] = "other", "another"
      request_stub.with(body: {items: items})
      request_signature.body = {items: sent}.to_json
      expect(subject.formatted_for_expectation).to eq(<<~DIFF)
        Body diff:
          items[3]: expected "SKU-4", got "other"
          items[4]: expected "SKU-5", got "another"
      DIFF
    end

    it "shows swapped null and false items without repeating the unchanged fields around them" do
      note = "x" * 1200
      request_stub.with(body: {orders: [{note: note, flags: [false, nil]}]})
      request_signature.body = {orders: [{note: note, flags: [nil, false]}]}.to_json
      expect(subject.formatted_for_expectation).to eq(<<~DIFF)
        Body diff:
          orders[0].flags[0]: expected false, got null
          orders[0].flags[1]: expected null, got false
      DIFF
    end

    it "shows literal values as JSON and preserves the spelling of a root value" do
      request_stub.with(body: 'null')
      request_signature.body = '{"note":"żółć","extra":null}'
      expect(subject.formatted_for_expectation).to include(
        '(root): expected null, got {"extra":null,"note":"żółć"}')
    end

    it "identifies a single missing array item and preserves its index" do
      request_stub.with(body: {"items" => [1, nil]})
      request_signature.body = '{"items":[1]}'
      expect(subject.formatted_for_expectation).to include("items[1]: expected null, but the item was missing")
    end

    it "puts corresponding JSON keys in the same order in both bodies" do
      request_stub.with(body: '{"shared":{"z":0,"a":1},"unused":2}')
      request_signature.body = '{"added":2,"shared":{"a":3,"z":4}}'
      expect(subject.formatted_for_expectation).to include(
        'Expected: {"shared":{"a":1,"z":0},"unused":2}',
        'Got:      {"added":2,"shared":{"a":3,"z":4}}')
    end

    it "keeps Ruby matchers out of Expected and Got" do
      request_stub.with(body: {email: /@/, quantity: 2})
      request_signature.body = '{"email":"nope","quantity":1}'
      expect(subject.formatted).to include("email: expected /@/, got", "quantity: expected 2, got 1")
    end

    it "shows the changed fields when a body has no JSON form" do
      request_stub.with(body: {"a" => "\xFF".b, "b" => 1})
      request_signature.body = '{"a":"x","b":2}'
      expect(subject.formatted_for_expectation).to eq(
        "Body diff:\n  a: expected \"\\xFF\", got \"x\"\n  b: expected 1, got 2\n")
    end

    it "preserves a binary key next to a UTF-8 value" do
      key = "caf\xC3\xA9".b
      request_stub.with(body: {key => "é"})
      request_signature.body = "{}"
      expect(subject.formatted_for_expectation).to include(
        "[#{key.inspect}]: expected \"é\", but the field was missing")
    end

    it "quotes literal field names that could be mistaken for an array index or nested path" do
      request_stub.with(body: {"" => {"user.id" => {"part[0]" => 10}}})
      request_signature.body = '{"":{"user.id":{}}}'
      expect(subject.formatted_for_expectation).to include(
        '[""]["user.id"]["part[0]"]: expected 10, but the field was missing')
    end

    it "keeps encoding differences visible when both bodies would serialize identically" do
      latin1 = "é".encode("ISO-8859-1")
      request_stub.with(body: {a: latin1, b: latin1})
      request_signature.body = '{"a":"é","b":"é"}'
      expect(subject.formatted_for_expectation).to include(
        "a: expected #{latin1.inspect}, got #{"é".to_json}",
        "b: expected #{latin1.inspect}, got #{"é".to_json}")
    end

    it "can show both bodies without calling a Ruby value's JSON serializer" do
      text = +"hello"
      def text.to_json(*)
        raise "formatted a user object as JSON"
      end
      request_stub.with(body: {a: text, b: 2})
      request_signature.body = '{"other":3}'
      expect(subject.formatted_for_expectation).to include('Expected: {"a":"hello","b":2}')
    end

    it "uses the shorter display under a stub after comparing a large flat object" do
      fields = (1..128).to_h { |i| ["key#{i}", i] }
      request_stub.with(body: fields)
      request_signature.body = '{}'
      expect(subject.formatted_for_expectation).to be_nil
      expect(subject.formatted).to start_with("Body mismatch:")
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
