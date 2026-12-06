require "spec_helper"

RSpec.describe WebMock::RequestSignatureSnippet do
  it("is real"){expect{subject}.not_to(raise_error)}

  subject { WebMock::RequestSignatureSnippet.new(request_signature) }

  let(:uri) { "http://example.com" }
  let(:method) { "GET" }

  let(:request_signature) { WebMock::RequestSignature.new(method, uri) }
  let(:request_signature_body) { {"key" => "different value"}.to_json }

  before :each do
    request_signature.headers = {"Content-Type" => "application/json"}
    request_signature.body = request_signature_body
  end

  describe "#stubbing_instructions" do
    context "with stubbing instructions turned off" do
      before :each do
        WebMock.hide_stubbing_instructions!
      end

      it "returns nil" do
        expect(subject.stubbing_instructions).to be nil
      end

      after :each do
        WebMock.show_stubbing_instructions!
      end
    end

    context "with stubbing instructions turned on" do
      it "returns a stub snippet" do
        expect(subject.stubbing_instructions).to include(
          "You can stub this request with the following snippet:"
        )
      end

      it "leaves the User-Agent header out of the snippet" do
        request_signature.headers = {"Content-Type" => "application/json", "User-Agent" => "Ruby"}

        expect(subject.stubbing_instructions).not_to include("User-Agent")
        expect(subject.stubbing_instructions).to include("'Content-Type'=>'application/json'")
        expect(request_signature.headers).to include("User-Agent" => "Ruby")
      end

      it "leaves the User-Agent header out for a body that can't be copied, such as Curb's form fields" do
        part = Object.new
        def part.dup
          raise TypeError, "allocator undefined"
        end
        request_signature.headers = {"User-Agent" => "Ruby"}
        request_signature.body = [part]

        expect(subject.stubbing_instructions).not_to include("User-Agent")
      end
    end
  end

  describe "#request_stubs" do
    context "when a stub's URL differs from the request URL only in a slash at the end" do
      let(:uri) { "http://example.com/users/" }

      before :each do
        WebMock.stub_request(:get, "http://example.com/users")
      end

      it "points out the slash after that stub" do
        expect(subject.request_stubs).to include(
          %(stub_request(:get, "http://example.com/users")\n\n#{WebMock::TrailingSlashHint::STUB_HINTS[:added]}\n)
        )
      end
    end

    before :each do
      WebMock.stub_request(:get, "https://www.example.com").with(body: {"a" => "b"})
    end

    context "when showing the body diff is turned off" do
      let(:uri) { "https://www.example.com" }

      before :each do
        WebMock.hide_body_diff!
      end

      it "returns does not show the body diff" do
        result = subject.request_stubs
        result.sub!("registered request stubs:\n\n", "")
        expect(result).to eq(
          "stub_request(:get, \"https://www.example.com/\").\n  with(\n    body: #{{"a" => "b"}})"
        )
      end

      after :each do
        WebMock.show_body_diff!
      end
    end

    context "when showing the body diff is turned on" do
      let(:uri) { "https://www.example.com" }
      it "shows the body diff" do
        result = subject.request_stubs
        result.sub!("registered request stubs:\n\n", "")
        expect(result).to eq(
          "stub_request(:get, \"https://www.example.com/\").\n  with(\n    body: #{{"a" => "b"}})\n\nBody mismatch:\n  Expected: {\"a\":\"b\"}\n  Got:      {\"key\":\"different value\"}\n"
        )
      end

      it "shows a JSON diff for a matching literal hash_including query" do
        WebMock.reset!
        WebMock.stub_request(:get, uri).with(query: hash_including("p" => "1"), body: {"a" => "b"})
        request_signature.uri = WebMock::Util::URI.normalize_uri("#{uri}?p=1&extra=2")
        expect(subject.request_stubs).to include("Body mismatch:")
      end

      it "omits JSON diffs for other methods and URLs, including a different query" do
        WebMock.stub_request(:post, uri).with(body: {"a" => "b"})
        WebMock.stub_request(:get, uri).with(query: {page: "2"}, body: {"a" => "b"})
        expect(subject.request_stubs.scan(/^Body (?:diff|mismatch):$/).size).to eq(1)
      end
    end

    context "when a stub declares the same JSON body as a string with keys in another order" do
      let(:method) { :post }
      let(:request_signature_body) { '{"b":2,"a":1}' }

      before :each do
        WebMock.stub_request(:post, "http://example.com").with(body: '{"a":1,"b":2}')
      end

      it "suggests declaring the body as a hash, once, after that stub" do
        result = subject.request_stubs
        expect(result).to include(
          "body: \"{\\\"a\\\":1,\\\"b\\\":2}\")\n\n#{WebMock::JsonBodyHint::STUB_HINT}\n"
        )
        expect(result.scan("Hint:").size).to eq(1)
      end

      it "does not suggest it when showing the body diff is turned off" do
        WebMock.hide_body_diff!
        expect(subject.request_stubs).not_to include("Hint:")
      ensure
        WebMock.show_body_diff!
      end
    end

    context "when a stub declares a JSON body whose numbers differ in type from the request" do
      let(:method) { :post }
      let(:request_signature_body) { '{"a":1}' }

      before :each do
        WebMock.stub_request(:post, "http://example.com").with(body: '{"a":1.0}')
      end

      it "shows the body diff without the hint" do
        result = subject.request_stubs
        expect(result).to include("Body diff:")
        expect(result).not_to include("Hint:")
      end
    end

    context "when stubs declare a hash body and the request body isn't valid JSON" do
      let(:method) { :post }
      let(:request_signature_body) { "{a: 1}" }

      before :each do
        WebMock.stub_request(:post, "http://example.com").with(body: {a: 1})
        WebMock.stub_request(:post, "http://example.com").with(body: {a: 2})
      end

      it "explains why once, after the stubs" do
        result = subject.request_stubs
        expect(result).to match(
          /\n\nHint: the request body isn't valid JSON \(.+\), so a stub above with a body declared as a hash, an array, hash_including or hash_excluding can't match it\. .+such as \{a: 1\}\.\n\z/
        )
        expect(result.scan("Hint:").size).to eq(1)
      end

      it "does not explain it when showing the body diff is turned off" do
        WebMock.hide_body_diff!
        expect(subject.request_stubs).not_to include("Hint:")
      ensure
        WebMock.show_body_diff!
      end
    end

    context "with no request stubs" do
      it "returns nil" do
        WebMock.reset!
        expect(subject.request_stubs).to be nil
      end
    end
  end
end
