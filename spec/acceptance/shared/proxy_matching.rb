# The including spec defines get_through_proxy(proxy), which makes a GET request
# to http://www.example.com/ with the given proxy URL, or with no proxy when it
# is nil, and returns the response body.
shared_examples "proxy matching" do
  before(:each) do
    WebMock.disable_net_connect!
    WebMock.reset!
  end

  let(:proxy_url) { "http://proxy.example.com:8080" }

  it "should match request with correct proxy" do
    stub_request(:get, "www.example.com").with(
      proxy: {"host" => "proxy.example.com", "port" => 8080}
    ).to_return(body: "proxied")

    expect(get_through_proxy(proxy_url)).to eq("proxied")
  end

  it "should not match request with wrong proxy" do
    stub_request(:get, "www.example.com").with(
      proxy: {"host" => "other-proxy.example.com", "port" => 8080}
    )

    expect { get_through_proxy(proxy_url) }.to raise_error(WebMock::NetConnectNotAllowedError)
  end

  it "should match request without proxy when proxy pattern is nil" do
    stub_request(:get, "www.example.com").with(proxy: nil).to_return(body: "direct")

    expect(get_through_proxy(nil)).to eq("direct")
  end

  it "should not match request with proxy when proxy pattern is nil" do
    stub_request(:get, "www.example.com").with(proxy: nil)

    expect { get_through_proxy(proxy_url) }.to raise_error(WebMock::NetConnectNotAllowedError)
  end

  it "should match request with proxy when no proxy pattern is specified" do
    stub_request(:get, "www.example.com").to_return(body: "any")

    expect(get_through_proxy(proxy_url)).to eq("any")
  end
end
