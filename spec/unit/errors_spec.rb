require 'spec_helper'

describe "errors" do
  describe WebMock::NetConnectNotAllowedError do
    describe "message" do
      it "shows the JSON diff when a matcher prints in a different encoding" do
        matcher = Object.new
        def matcher.pretty_print(printer)
          printer.text("validité".encode("ISO-8859-1"))
        end
        stub_request(:post, "www.example.com").with(body: {value: matcher})
        signature = WebMock::RequestSignature.new(:post, "www.example.com",
          body: '{"value":"déjà"}', headers: {"Content-Type" => "application/json"})

        message = WebMock::NetConnectNotAllowedError.new(signature).message
        expect(message).to include("Body diff:", "validité")
      end

      it "is built when a stub and the request have bodies in incompatible encodings" do
        stub_request(:post, "www.example.com").with(body: "café")
        signature = WebMock::RequestSignature.new(:post, "www.example.org", body: "\xFF\xFE".b)

        message = WebMock::NetConnectNotAllowedError.new(signature).message

        expect(message).to start_with(
          "Real HTTP connections are disabled. Unregistered request: POST http://www.example.org/ with body '\\xFF\\xFE'")
        # The snippet writes the body with #inspect, which escapes it in a locale that isn't UTF-8.
        expect(message).to include("body: #{"café".inspect}")
      end

      it "is built when the request body and a header have incompatible encodings" do
        signature = WebMock::RequestSignature.new(:post, "www.example.org", body: "café", headers: {"X-Blob" => "\xFF".b})

        message = WebMock::NetConnectNotAllowedError.new(signature).message

        expect(message).to include("with body 'café' with headers {'X-Blob'=>'\\xFF'}")
        expect(message).to include("body: #{"café".inspect}")
      end

      it "should have message with request signature and snippet" do
        allow(WebMock::RequestStub).to receive(:from_request_signature).and_return(request_stub)
        allow(WebMock::StubRequestSnippet).to receive(:new).
           with(request_stub).and_return(stub_result)

        expected =  \
          "Real HTTP connections are disabled. Unregistered request: #{request_signature}" \
          "\n\nYou can stub this request with the following snippet:" \
          "\n\n#{stub_result}" \
          "\n\n============================================================"
        expect(WebMock::NetConnectNotAllowedError.new(request_signature).message).to eq(expected)
      end

      it "should have message with registered stubs if available" do
        allow(WebMock::StubRegistry.instance).to receive(:request_stubs).and_return([request_stub])
        allow(WebMock::RequestStub).to receive(:from_request_signature).and_return(request_stub)
        allow(WebMock::StubRequestSnippet).to receive(:new).
           with(request_stub).and_return(stub_result)

        expected =  \
          "Real HTTP connections are disabled. Unregistered request: #{request_signature}" \
          "\n\nYou can stub this request with the following snippet:" \
          "\n\n#{stub_result}" \
          "\n\nregistered request stubs:" \
          "\n\n#{stub_result}" \
          "\n\n============================================================"
        expect(WebMock::NetConnectNotAllowedError.new(request_signature).message).to eq(expected)
      end

      it "suggests allowing Selenium for a blocked Selenium driver request" do
        signature = WebMock::RequestSignature.new(:post, "https://grid.example/session", headers: {"User-Agent" => "selenium/4.55.0"})
        WebMock.disable_net_connect! do
          message = WebMock::NetConnectNotAllowedError.new(signature).message
          expect(message).to include("WebMock.disable_net_connect!(allow: :selenium)")
          expect(message.index("Hint:")).to be < message.index("You can stub this request")
        end
      end

      it "omits the Selenium hint when the exception is already configured" do
        signature = WebMock::RequestSignature.new(:get, "https://grid.example", headers: {"User-Agent" => "selenium/4.55"})
        WebMock.disable_net_connect!(allow: ["api.example", [:selenium]]) do
          expect(WebMock::NetConnectNotAllowedError.new(signature).message).not_to include("Hint:")
        end
      end

      it "omits the Selenium allowance hint when blocking Selenium is intentional or instructions are hidden" do
        signature = WebMock::RequestSignature.new(:get, "https://grid.example", headers: {"User-Agent" => "selenium/4.55"})
        WebMock.allow_net_connect!(disallow: :selenium) do
          expect(WebMock::NetConnectNotAllowedError.new(signature).message).not_to include("Hint:")
        end
        WebMock.disable_net_connect! do
          allow(WebMock).to receive(:show_stubbing_instructions?).and_return(false)
          expect(WebMock::NetConnectNotAllowedError.new(signature).message).not_to include("Hint:")
        end
      end

      it "should not be caught by a rescue block without arguments" do
        allow(WebMock::RequestStub).to receive(:from_request_signature).and_return(request_stub)
        allow(WebMock::StubRequestSnippet).to receive(:new).
          with(request_stub).and_return(stub_result)

        exception = WebMock::NetConnectNotAllowedError.new(request_signature)

        expect do
          begin
            raise exception
          rescue
            raise "exception should not be caught"
          end
        end.to raise_exception exception
      end

      it "should print body diff if available" do
        request_signature = WebMock::RequestSignature.new(:post, "www.example.com",
          body: '{"test":"other"}', headers: {"Content-Type" => "application/json"})
        request_stub = WebMock::RequestStub.new(:post, "www.example.com").with(body: {"test" => "value"})
        allow(WebMock::StubRegistry.instance).to receive(:request_stubs).and_return([request_stub])
        allow(WebMock::RequestStub).to receive(:from_request_signature).and_return(request_stub)
        allow(WebMock::StubRequestSnippet).to receive(:new).
           with(request_stub).and_return(stub_result)
        expected =  \
          "Real HTTP connections are disabled. Unregistered request: #{request_signature}" \
          "\n\nYou can stub this request with the following snippet:" \
          "\n\n#{stub_result}" \
          "\n\nregistered request stubs:" \
          "\n\n#{stub_result}" \
          "\n\nBody diff:\n  test: expected \"value\", got \"other\"" \
          "\n\n\n============================================================"
        expect(WebMock::NetConnectNotAllowedError.new(request_signature).message).to eq(expected)
      end

      context "WebMock.show_body_diff? is false" do
        before do
          WebMock.hide_body_diff!
        end

        after do
          WebMock.show_body_diff!
        end
        it "should not show body diff" do
          request_signature = WebMock::RequestSignature.new(:post, "www.example.com")
          request_stub = WebMock::RequestStub.new(:post, "www.example.com").with(body: {"test" => "value"})
          allow(WebMock::StubRegistry.instance).to receive(:request_stubs).and_return([request_stub])
          allow(WebMock::RequestStub).to receive(:from_request_signature).and_return(request_stub)
          allow(WebMock::StubRequestSnippet).to receive(:new).
             with(request_stub).and_return(stub_result)
          expect(WebMock::RequestBodyDiff).not_to receive(:new)
          expected =  \
            "Real HTTP connections are disabled. Unregistered request: #{request_signature}" \
            "\n\nYou can stub this request with the following snippet:" \
            "\n\n#{stub_result}" \
            "\n\nregistered request stubs:" \
            "\n\n#{stub_result}" \
            "\n\n============================================================"
          expect(WebMock::NetConnectNotAllowedError.new(request_signature).message).to eq(expected)
        end
      end

      context "WebMock.show_stubbing_instructions? is false" do
        before do
          WebMock.hide_stubbing_instructions!
        end

        it "should have message with request signature and snippet" do
          allow(WebMock::RequestStub).to receive(:from_request_signature).and_return(request_stub)
          allow(WebMock::StubRequestSnippet).to receive(:new).
            with(request_stub).and_return(stub_result)

          expected =  \
            "Real HTTP connections are disabled. Unregistered request: #{request_signature}" \
            "\n\n============================================================"
          expect(WebMock::NetConnectNotAllowedError.new(request_signature).message).to eq(expected)
        end

        it "should have message with registered stubs if available" do
          allow(WebMock::StubRegistry.instance).to receive(:request_stubs).and_return([request_stub])
          allow(WebMock::RequestStub).to receive(:from_request_signature).and_return(request_stub)
          allow(WebMock::StubRequestSnippet).to receive(:new).
            with(request_stub).and_return(stub_result)
          allow(request_stub).to receive(:request_pattern).and_return(body_pattern)

          expected =  \
            "Real HTTP connections are disabled. Unregistered request: #{request_signature}" \
            "\n\nregistered request stubs:" \
            "\n\n#{stub_result}" \
            "\n\n============================================================"
          expect(WebMock::NetConnectNotAllowedError.new(request_signature).message).to eq(expected)
        end
      end
    end

    let(:request_signature) { double(:request_signature, to_s: "GET https://example.test/", headers: nil) }
    let(:stub_result)       { double(:stub_result, to_s: rand(10**20).to_s) }
    let(:request_stub)      { double(:request_stub, request_pattern: nil) }
    let(:body_pattern)      { double(:body_pattern, body_pattern: nil)}
  end
end
