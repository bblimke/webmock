WebMock
=======
[![Gem Version](https://badge.fury.io/rb/webmock.svg)](http://badge.fury.io/rb/webmock)
[![Build Status](https://github.com/bblimke/webmock/actions/workflows/CI.yml/badge.svg?branch=master)](https://github.com/bblimke/webmock/actions)
[![Mentioned in Awesome Ruby](https://awesome.re/mentioned-badge.svg)](https://github.com/markets/awesome-ruby)

Library for stubbing and setting expectations on HTTP requests in Ruby.

Features
--------

* Stubbing HTTP requests at low http client lib level (no need to change tests when you change HTTP library)
* Setting and verifying expectations on HTTP requests
* Matching requests based on method, URI, headers, body and proxy
* Smart matching of the same URIs in different representations (also encoded and non encoded forms)
* Smart matching of the same headers in different representations.
* Support for Test::Unit
* Support for RSpec
* Support for MiniTest

Supported HTTP libraries
------------------------

* [Async::HTTP::Client](https://github.com/socketry/async-http)
* [Curb](https://github.com/taf2/curb) (`Curl::Easy` and `Curl::Multi`)
* [EM-HTTP-Request](https://github.com/igrigorik/em-http-request)
* [Excon](https://github.com/excon/excon)
* [HTTPClient](https://github.com/nahi/httpclient)
* [HTTP Gem (also known as http.rb)](https://github.com/httprb/http)
* [httpx](https://honeyryderchuck.gitlab.io/httpx/wiki/Webmock-Adapter)
* [Manticore](https://github.com/cheald/manticore)
* [Net::HTTP](https://ruby-doc.org/stdlib-2.7.0/libdoc/net/http/rdoc/Net/HTTP.html) and other libraries based on Net::HTTP, e.g.:
  * [HTTParty](https://github.com/jnunemaker/httparty)
  * [REST Client](https://github.com/rest-client/rest-client)
* [Patron](https://github.com/toland/patron)
* [Typhoeus](https://github.com/typhoeus/typhoeus) (currently only Typhoeus::Hydra)

Supported Ruby Interpreters
---------------------------
* MRI 3.0
* MRI 3.1
* MRI 3.2
* MRI 3.3
* MRI 3.4
* MRI 4.0
* MRI 4.1
* JRuby 9.4 or later

### Using Patron or em-http-request on Ruby 4.1

If you use Patron, upgrade to 0.14.0 or later.

If you use em-http-request, its dependency EventMachine 1.2.7 won't compile on Ruby 4.1. Until EventMachine releases [the fix](https://github.com/eventmachine/eventmachine/commit/79f05e4c2853167c4f70fe39c1a9555ff04cf5f1), add this to your Gemfile.

```ruby
gem 'eventmachine', git: 'https://github.com/eventmachine/eventmachine.git',
                    ref: '79f05e4c2853167c4f70fe39c1a9555ff04cf5f1'
```

## Installation

```bash
gem install webmock
```
or alternatively:

```ruby
# add to your Gemfile
group :test do
  gem "webmock"
end
```

### or to install the latest development version from github master

```bash
git clone http://github.com/bblimke/webmock.git
cd webmock
rake install
```

## Upgrading from v1.x to v2.x

WebMock 2.x has changed somewhat since version 1.x. Changes are listed in [CHANGELOG.md](CHANGELOG.md)

## Setup

### Cucumber

Create a file `features/support/webmock.rb` with the following contents:

```ruby
require 'webmock/cucumber'
```

### MiniTest

Add the following code to `test/test_helper`:

```ruby
require 'webmock/minitest'
```

### RSpec

Add the following code to `spec/spec_helper`:

```ruby
require 'webmock/rspec'
```

If your app makes HTTP requests while it loads, declare boot stubs with `WebMock.stub_request` before loading it. Those stubs and requests are visible to the first example. To discard both after boot, call `WebMock.reset!`. To keep the stubs and clear only the request history, call `WebMock.reset_executed_requests!`.

If you call `RSpec::Core::Runner.run` from your own process and need real HTTP afterward, call `WebMock.disable!` in an `ensure`. RSpec skips suite hooks on a dry run or when a spec file fails to load. If you reload your application between suites, call `WebMock.enable!` before it defines new `Net::HTTP` subclasses.

### Test::Unit

Add the following code to `test/test_helper.rb`

```ruby
require 'webmock/test_unit'
```

### What the test framework integrations do

`webmock/rspec`, `webmock/minitest`, `webmock/test_unit` and `webmock/cucumber` do three things:

* They enable WebMock as soon as they are required, so require them before loading your application. A `Net::HTTP` subclass or client instance created before WebMock is enabled still uses the original class, and its requests reach the network. The RSpec integration also enables WebMock before each suite run and disables it in `after(:suite)`.
* They call `WebMock.reset!` after every example, test or scenario. This removes the stubs declared with `stub_request` and the history of requests, so a stub declared in RSpec's `before(:all)` or `before(:context)`, or in a minitest-hooks `before_all`, is gone after the first example. Declare such stubs in `before(:each)` or `setup` instead, or use [global stubs](#global-stubs), which `WebMock.reset!` keeps. If you override `teardown` in Minitest, call `super`, or WebMock's reset doesn't run.
* They leave the net connect settings alone. By default WebMock blocks real requests. `WebMock.allow_net_connect!` allows them all, and `WebMock.disable_net_connect!` blocks them again, except for what its options allow, such as `allow_localhost: true`. Each setting stays in effect for every later example until you change it, and each call to `disable_net_connect!` replaces the `allow`, `allow_localhost` and `net_http_connect_on_start` options given before.

Requiring one of these files in a spec helper or in any spec file enables WebMock for the whole run, not only for that file. To use WebMock only in some examples, require `webmock` and set it up yourself, for example for RSpec examples tagged with `:webmock`:

```ruby
require 'webmock'
require 'webmock/rspec/matchers'

WebMock::AssertionFailure.error_class = RSpec::Expectations::ExpectationNotMetError

RSpec.configure do |config|
  config.include WebMock::API, :webmock
  config.include WebMock::Matchers, :webmock

  config.around(:each, :webmock) do |example|
    WebMock.enable!
    WebMock.disable_net_connect!
    example.run
  ensure
    WebMock.reset!
    WebMock.disable!
  end
end
```

Examples without the tag then make real requests. Create HTTP clients inside each example: a client created while WebMock was disabled isn't intercepted, and a Curb or HTTPClient object created in a tagged example is still intercepted after it.

Enabling WebMock and allowing real requests are separate settings. `WebMock.enable!` and `WebMock.disable!` decide whether WebMock intercepts requests at all. `WebMock.disable_net_connect!` and `WebMock.allow_net_connect!` decide what happens to an intercepted request that no stub matches. While WebMock is disabled, it doesn't intercept requests, so these settings only take effect once it is enabled again.

### Outside a test framework

You can also use WebMock outside a test framework:

```ruby
require 'webmock'
include WebMock::API

WebMock.enable!
```

# Examples

## Stubbing

### Stubbed request based on uri only and with the default response

```ruby
stub_request(:any, "www.example.com")

Net::HTTP.get("www.example.com", "/")    # ===> Success
```

### Stubbing requests based on method, uri, body and headers

```ruby
stub_request(:post, "www.example.com").
  with(body: "abc", headers: { 'Content-Length' => 3 })

uri = URI.parse("http://www.example.com/")
req = Net::HTTP::Post.new(uri.path)
req['Content-Length'] = 3

res = Net::HTTP.start(uri.host, uri.port) do |http|
  http.request(req, "abc")
end    # ===> Success
```

### Matching request body and headers against regular expressions

```ruby
stub_request(:post, "www.example.com").
  with(body: /world$/, headers: {"Content-Type" => /image\/.+/}).
  to_return(body: "abc")

uri = URI.parse('http://www.example.com/')
req = Net::HTTP::Post.new(uri.path)
req['Content-Type'] = 'image/png'

res = Net::HTTP.start(uri.host, uri.port) do |http|
  http.request(req, 'hello world')
end    # ===> Success
```

For multipart uploads made with Net::HTTP's `set_form`, use a regexp such as `with(body: /filename="report\.pdf"/)` to match part of the encoded form. WebMock records forms given as hashes or arrays, including uploads from regular files, tempfiles, `StringIO`, and gzip readers over those. A form given as an enumerator, or containing a pipe, a file that transcodes on read, or a custom reader such as `Rack::Test::UploadedFile`, has a `nil` body in WebMock. A real request can still send it.

### Matching request body against a hash. Body can be URL-Encoded, JSON or XML.

```ruby
stub_request(:post, "www.example.com").
  with(body: {data: {a: '1', b: 'five'}})

RestClient.post('www.example.com', "data[a]=1&data[b]=five",
  content_type: 'application/x-www-form-urlencoded')    # ===> Success

RestClient.post('www.example.com', '{"data":{"a":"1","b":"five"}}',
  content_type: 'application/json')    # ===> Success

RestClient.post('www.example.com', '<data a="1" b="five" />',
  content_type: 'application/xml')    # ===> Success
```

A body declared as a string must match the request body exactly. For JSON, that includes key order and whitespace, so declare the body as a hash to match it as JSON, for example `with(body: JSON.parse(json_string))`.

### Matching request body against partial hash.

```ruby
stub_request(:post, "www.example.com").
  with(body: hash_including({data: {a: '1', b: 'five'}}))

RestClient.post('www.example.com', "data[a]=1&data[b]=five&x=1",
:content_type => 'application/x-www-form-urlencoded')    # ===> Success

stub_request(:post, "www.example.com").
  with(body: hash_including(id: /\d/))

RestClient.post('www.example.com', "id=1",
:content_type => 'application/x-www-form-urlencoded')    # ===> Success
```

### Matching request body against excluding partial hash.

```ruby
stub_request(:post, "www.example.com").
  with(body: hash_excluding({data: {a: '2', b: 'six'}}))

RestClient.post('www.example.com', "data[a]=1&data[b]=five&x=1",
:content_type => 'application/x-www-form-urlencoded')    # ===> Success
RestClient.post('www.example.com', "data[a]=2&data[b]=six&x=1",
:content_type => 'application/x-www-form-urlencoded')    # ===> Failure
```

### Matching custom request headers

```ruby
stub_request(:any, "www.example.com").
  with(headers:{ 'Header-Name' => 'Header-Value' })

uri = URI.parse('http://www.example.com/')
req = Net::HTTP::Post.new(uri.path)
req['Header-Name'] = 'Header-Value'

res = Net::HTTP.start(uri.host, uri.port) do |http|
  http.request(req, 'abc')
end    # ===> Success
```

### Matching multiple headers with the same name

```ruby
stub_request(:get, 'www.example.com').
  with(headers: {'Accept' => ['image/jpeg', 'image/png'] })

req = Net::HTTP::Get.new("/")
req['Accept'] = ['image/png']
req.add_field('Accept', 'image/jpeg')
Net::HTTP.start("www.example.com") {|http| http.request(req) }    # ===> Success
```

### Matching headers with hash_including or hash_excluding

A header given without a value matches any value.

```ruby
stub_request(:get, "www.example.com").
  with(headers: hash_including("Authorization"))

stub_request(:get, "www.example.com").
  with(headers: hash_excluding("Authorization"))    # requests without an Authorization header
```

### Matching an explicitly configured proxy

Use `with(proxy: ...)` to check which proxy your code passes to its HTTP client.
For example, this stub matches a request made through the proxy on port 3128:

```ruby
url = "http://api.example.com/orders"
stub_request(:get, url).with(proxy: "proxy.example.com:3128")

http = Net::HTTP.new("api.example.com", 80, "proxy.example.com", 3128)
http.get("/orders")

assert_requested(:get, url, proxy: { host: "proxy.example.com", port: 3128 })
```

A URL without a scheme means HTTP. Include the port to check it, for example
`proxy.example.com:3128`. A hash checks only the fields you give
(`host`, `port`, `scheme`, `username`, or `password`). A regexp matches the
proxy URL without credentials.

`with(proxy: nil)` matches when the client has no proxy set in code, even if
`http_proxy` or `https_proxy` is set in the environment. Leave out `proxy:`
to match either way. If a wrapper such as Faraday reads an environment variable
and passes its value to Net::HTTP, WebMock sees an explicitly configured proxy.

Net::HTTP, Excon, Patron, Curb and Typhoeus support proxy matching. Using a
proxy matcher with another client raises an error explaining which clients
support it.

### Matching requests against provided block

```ruby
stub_request(:post, "www.example.com").with { |request| request.body == "abc" }
RestClient.post('www.example.com', 'abc')    # ===> Success
```

### Request with basic authentication header

```ruby
stub_request(:get, "www.example.com").with(basic_auth: ['user', 'pass'])
# or
# stub_request(:get, "www.example.com").
#   with(headers: {'Authorization' => "Basic #{ Base64.strict_encode64('user:pass').chomp}"})

Net::HTTP.start('www.example.com') do |http|
  req = Net::HTTP::Get.new('/')
  req.basic_auth 'user', 'pass'
  http.request(req)
end    # ===> Success
```

##### Important! Since version 2.0.0, WebMock does not match credentials provided in Authorization header and credentials provided in the userinfo of a url. I.e. `stub_request(:get, "user:pass@www.example.com")` does not match a request with credentials provided in the Authorization header.

### Request with basic authentication in the url

```ruby
stub_request(:get, "user:pass@www.example.com")

RestClient.get('user:pass@www.example.com')    # ===> Success
```

### Matching uris using regular expressions

```ruby
stub_request(:any, /example/)

Net::HTTP.get('www.example.com', '/')    # ===> Success
```

### Matching uris using lambda

```ruby
stub_request(:any, ->(uri) { true })
```

### Matching uris using RFC 6570 - Basic Example

```ruby
uri_template = Addressable::Template.new "www.example.com/{id}/"
stub_request(:any, uri_template)

Net::HTTP.get('www.example.com', '/webmock/')    # ===> Success
```

### Matching uris using RFC 6570 - Advanced Example

```ruby
uri_template =
  Addressable::Template.new "www.example.com/thing/{id}.json{?x,y,z}{&other*}"
stub_request(:any, uri_template)

Net::HTTP.get('www.example.com',
  '/thing/5.json?x=1&y=2&z=3&anyParam=4')    # ===> Success
```

### Matching any query params

```ruby
stub_request(:get, "www.example.com").with(query: :any)

RestClient.get("http://www.example.com/?q=example")    # ===> Success
RestClient.get("http://www.example.com/")              # ===> Success
```

### Matching query params using hash

```ruby
stub_request(:get, "www.example.com").with(query: {"a" => ["b", "c"]})

RestClient.get("http://www.example.com/?a[]=b&a[]=c")    # ===> Success
```

### Matching partial query params using hash

```ruby
stub_request(:get, "www.example.com").
  with(query: hash_including({"a" => ["b", "c"]}))

RestClient.get("http://www.example.com/?a[]=b&a[]=c&x=1")    # ===> Success
```

### Matching partial query params using hash_excluding

```ruby
stub_request(:get, "www.example.com").
  with(query: hash_excluding({"a" => "b"}))

RestClient.get("http://www.example.com/?a=b")    # ===> Failure
RestClient.get("http://www.example.com/?a=c")    # ===> Success
RestClient.get("http://www.example.com/")        # ===> Success
```

### Matching repeated query params

When an API expects the same key more than once, put the values in the URL or pass a query string to `with`:

```ruby
stub_request(:get, "www.example.com/messages").
  with(query: "header=From&header=Reply-To")
```

This stub requires both values in that order. A request with only `header=Reply-To`, or with those two values reversed, won't match. If the stub specifies several parameter names, those names can appear in any order. A hash such as `{header: ["From", "Reply-To"]}` describes bracketed parameters (`header[]=From&header[]=Reply-To`).

With `:flat_array` notation, repeated values match in any order. In this mode, a query matcher such as `hash_including(a: "1")` or `hash_excluding(a: "1")` cannot match, even on a URL without a query. Query hashes on regexp or template URIs and hash patterns for URL-encoded form bodies also cannot match. This setting applies to the whole test suite.

### Stubbing with custom response

```ruby
stub_request(:any, "www.example.com").
  to_return(body: "abc", status: 200,
    headers: { 'Content-Length' => 3 })

Net::HTTP.get("www.example.com", '/')    # ===> "abc"
```

Set appropriate Content-Type for HTTParty's `parsed_response`.

```ruby
stub_request(:any, "www.example.com").to_return body: '{}', headers: {content_type: 'application/json'}
```

For JSON, `to_return_json` sets it for you:

```ruby
stub_request(:any, "www.example.com").to_return_json(body: {})
```

Use `body_chunks:` to test how your code handles a message split across multiple reads.

```ruby
stub_request(:get, "www.example.com/stream").to_return(body_chunks: ["hel", "lo"])
```

Net::HTTP, Curb, Typhoeus, and Excon support streaming the chunks. Reading the whole body returns `"hello"` with any adapter.

### Response with body specified as IO object

```ruby
File.open('/tmp/response_body.txt', 'w') { |f| f.puts 'abc' }

stub_request(:any, "www.example.com").
  to_return(body: File.new('/tmp/response_body.txt'), status: 200)

Net::HTTP.get('www.example.com', '/')    # ===> "abc\n"
```

### Response with JSON body

```ruby

stub_request(:any, "www.example.com").
  to_return_json(body: {foo: "bar"})

Net::HTTP.get('www.example.com', '/') # ===> "{\"foo\": \"bar\"}"
```

`to_return_json` encodes the body and sets the `Content-Type` header to `application/json`, so there is no need to call `to_json` or set the header yourself. A `Content-Type` given in `headers` takes precedence.

A `File` or `Pathname` body is returned as it is, so it should hold JSON that is already encoded:

```ruby
stub_request(:get, "www.example.com").
  to_return_json(body: Pathname.new('spec/fixtures/response.json'))
```

As with `to_return`, the file is read and closed when the stub is declared, so later changes to it don't affect the response. To read the file on every request, return it from a lambda. A lambda that returns a `File` must open a new one each time, since each one is closed after it is read.

```ruby
stub_request(:get, "www.example.com").
  to_return_json(body: -> { Pathname.new('spec/fixtures/response.json') })
```

### Response with custom status message

```ruby
stub_request(:any, "www.example.com").
  to_return(status: [500, "Internal Server Error"])

req = Net::HTTP::Get.new("/")
Net::HTTP.start("www.example.com") { |http| http.request(req) }.
  message    # ===> "Internal Server Error"
```

### Replaying raw responses recorded with `curl -is`

```
curl -is www.example.com > /tmp/example_curl_-is_output.txt
```

```ruby
raw_response_file = File.new("/tmp/example_curl_-is_output.txt")
```

   from file

```ruby
stub_request(:get, "www.example.com").to_return(raw_response_file)
```

   or string

```ruby
stub_request(:get, "www.example.com").to_return(raw_response_file.read)
```

### Responses dynamically evaluated from block

```ruby
stub_request(:any, 'www.example.net').
  to_return { |request| {body: request.body} }

RestClient.post('www.example.net', 'abc')    # ===> "abc"
```

### Responses dynamically evaluated from lambda

```ruby
stub_request(:any, 'www.example.net').
  to_return(lambda { |request| {body: request.body} })

RestClient.post('www.example.net', 'abc')    # ===> "abc"
```

### Dynamically evaluated raw responses recorded with `curl -is`

`curl -is www.example.com > /tmp/www.example.com.txt`

```ruby
stub_request(:get, "www.example.com").
  to_return(lambda { |request| File.new("/tmp/#{request.uri.host.to_s}.txt") })
```

### Responses with dynamically evaluated parts

```ruby
stub_request(:any, 'www.example.net').
  to_return(body: lambda { |request| request.body })

RestClient.post('www.example.net', 'abc')    # ===> "abc"
```

### Rack responses

```ruby
class MyRackApp
  def self.call(env)
    [200, {}, ["Hello"]]
  end
end

stub_request(:get, "www.example.com").to_rack(MyRackApp)

RestClient.post('www.example.com')    # ===> "Hello"
```

WebMock does not set `rack.session` in the Rack env, just as a real server would not. If your app needs a session, include session middleware in the app you pass to `to_rack`.

### Raising errors

#### Exception declared by class

```ruby
stub_request(:any, 'www.example.net').to_raise(StandardError)

RestClient.post('www.example.net', 'abc')    # ===> StandardError
```

#### or by exception instance

```ruby
stub_request(:any, 'www.example.net').to_raise(StandardError.new("some error"))
```

#### or by string

```ruby
stub_request(:any, 'www.example.net').to_raise("some error")
```

### Raising timeout errors

```ruby
stub_request(:any, 'www.example.net').to_timeout

RestClient.post('www.example.net', 'abc')    # ===> RestClient::RequestTimeout
```

### Curb multi requests

`Curl::Multi` matches each handle against stubs when it is added. An unstubbed
handle raises `WebMock::NetConnectNotAllowedError` from `multi.add` unless its
URL is allowed by WebMock's network settings. Stubbed handles complete when
`multi.perform` runs; allowed handles still run together on curb's native multi
loop. Both kinds of requests are recorded and invoke callbacks, including
`WebMock.after_request`. Callbacks registered with `real_requests_only: true`
receive only real transfers.

This also applies to `Curl::Multi.get`, `post`, `put` and `http`, and the `Curl.get`
and `Curl.post` convenience methods. Create the multi and easy handles after
WebMock is enabled, as with `Curl::Easy` requests.

### Multiple responses for repeated requests

```ruby
stub_request(:get, "www.example.com").
  to_return({body: "abc"}, {body: "def"})
Net::HTTP.get('www.example.com', '/')    # ===> "abc"
Net::HTTP.get('www.example.com', '/')    # ===> "def"

#after all responses are used the last response will be returned infinitely

Net::HTTP.get('www.example.com', '/')    # ===> "def"
```

### Multiple responses using chained `to_return()`, `to_raise()` or `to_timeout` declarations

```ruby
stub_request(:get, "www.example.com").
  to_return({body: "abc"}).then.
  to_return({body: "def"}).then.
  to_raise(MyException)

Net::HTTP.get('www.example.com', '/')    # ===> "abc"
Net::HTTP.get('www.example.com', '/')    # ===> "def"
Net::HTTP.get('www.example.com', '/')    # ===> MyException raised
```

Without a block, `.then` is optional between responses. With a block, `stub.then { |s| ... }` yields the stub and returns the block's result, just like Ruby's `then`.

### Specifying number of times given response should be returned

```ruby
stub_request(:get, "www.example.com").
  to_return({body: "abc"}).times(2).then.
  to_return({body: "def"})

Net::HTTP.get('www.example.com', '/')    # ===> "abc"
Net::HTTP.get('www.example.com', '/')    # ===> "abc"
Net::HTTP.get('www.example.com', '/')    # ===> "def"
```

### Removing unused stubs

```ruby
stub_get = stub_request(:get, "www.example.com")
remove_request_stub(stub_get)
```

### Real requests to network can be allowed or disabled

```ruby
WebMock.allow_net_connect!

stub_request(:any, "www.example.com").to_return(body: "abc")

Net::HTTP.get('www.example.com', '/')    # ===> "abc"

Net::HTTP.get('www.something.com', '/')    # ===> /.+Something.+/

WebMock.disable_net_connect!

Net::HTTP.get('www.something.com', '/')    # ===> Failure
```

### Block real requests to selected hosts or URLs

```ruby
WebMock.allow_net_connect!(disallow: ["billing.example.com"])
```

This allows real requests to other hosts. A request to `billing.example.com` needs a matching stub or it raises `WebMock::NetConnectNotAllowedError`. Each call to `allow_net_connect!` replaces the previous list.

`disallow:` accepts the same hosts, URLs, regular expressions, callables and `:selenium` rule as `allow:`. A URL with a path matches that exact path and query, so blocking `https://api.example/charge` still allows `https://api.example/charge?id=1`. Use a host name to block every path on that host.

Patron follows a stubbed redirect according to `session.max_redirects`. Stub each destination, or set the limit to `0` to test the redirect response itself. When Patron, Curb, or Typhoeus follows redirects from a real response inside libcurl, WebMock checks only the request handed to libcurl. For direct access to an async-http connection pool, use a host rule because WebMock sees only the pool endpoint.

### External requests can be disabled while allowing localhost

```ruby
WebMock.disable_net_connect!(allow_localhost: true)

Net::HTTP.get('www.something.com', '/')    # ===> Failure

Net::HTTP.get('localhost:9887', '/')    # ===> Allowed. Perhaps to Selenium?
```

### Allow Selenium to reach its driver

```ruby
WebMock.disable_net_connect!(allow: :selenium)
```

This allows requests with a `User-Agent` starting with `selenium/` on any host or port. It works with a local driver on a dynamic port or a remote Selenium Grid. Other requests still need a stub or their own entry in `allow:`. You can combine rules, for example `allow: [:selenium, "api.example.test"]`.

For a **local driver**, use `selenium-webdriver` 4.55.0 or newer. Older versions can send a plain Ruby user agent during startup or shutdown, so starting the driver or calling `quit` can fail. If you cannot upgrade, allow the driver's host and port. Remote Grid commands already use the Selenium user agent in earlier 4.x releases. If you set a custom user agent, keep the `selenium/` prefix or allow the Grid address.

**Capybara** sends its own `GET /__identify__` to the application server. If that request is blocked, add the app server's URL to the list, for example `allow: [:selenium, "http://127.0.0.1:9887/__identify__"]` for an app on port 9887.

**VCR** decides which requests to record or replay while it is active. To let driver commands through without recording them, add this to your VCR configuration:

```ruby
VCR.configure do |c|
  c.ignore_request { |r| Array(r.headers["User-Agent"]).first.to_s.start_with?("selenium/") }
end
```

Third-party adapters must pass request headers to WebMock for the Selenium rule to work. HTTPX 1.8.4 checks only the URI. With that adapter, use a host or URL in `allow:` or `disallow:`.

### External requests can be disabled while allowing specific requests

Allowed requests can be specified in a number of ways.

With a `String` specifying a host name:

```ruby
WebMock.disable_net_connect!(allow: 'www.example.org')

RestClient.get('www.something.com', '/')    # ===> Failure
RestClient.get('www.example.org', '/')      # ===> Allowed
RestClient.get('www.example.org:8080', '/') # ===> Allowed
```

With a `String` specifying a host name and a port:

```ruby
WebMock.disable_net_connect!(allow: 'www.example.org:8080')

RestClient.get('www.something.com', '/')    # ===> Failure
RestClient.get('www.example.org', '/')      # ===> Failure
RestClient.get('www.example.org:8080', '/') # ===> Allowed
```

With a `String` specifying a full URL:

```ruby
WebMock.disable_net_connect!(allow: 'https://www.example.org/health')

RestClient.get('https://www.example.org/health')        # ===> Allowed
RestClient.get('https://www.example.org/health?full=1') # ===> Failure
RestClient.get('https://www.example.org/health/db')     # ===> Failure
RestClient.get('https://www.example.org/')              # ===> Failure
```

A URL with a path allows only that path and query string. URLs are compared the same way as in stubs, so the default port, letter case in the host, and the order and encoding of query parameters don't matter.

A URL without a path or query, such as `https://www.example.org`, allows every path on that scheme, host and port. Adding the trailing slash (`https://www.example.org/`) allows only the root path `/` with no query string. To allow every path under a prefix, use a `Regexp`.

With a `Regexp` matching the URI:

```ruby
WebMock.disable_net_connect!(allow: %r{ample\.org/foo})

RestClient.get('www.example.org', '/foo/bar') # ===> Allowed
RestClient.get('sample.org', '/foo')          # ===> Allowed
RestClient.get('sample.org', '/bar')          # ===> Failure
```

With an object that responds to `#call`, receiving a `URI` object and returning a boolean:

```ruby
denylist = ['google.com', 'facebook.com', 'apple.com']
allowed_sites = lambda{|uri|
  denylist.none?{|site| uri.host.include?(site) }
}
WebMock.disable_net_connect!(allow: allowed_sites)

RestClient.get('www.example.org', '/')  # ===> Allowed
RestClient.get('www.facebook.com', '/') # ===> Failure
RestClient.get('apple.com', '/')        # ===> Failure
```

With an `Array` of any of the above:

```ruby
WebMock.disable_net_connect!(allow: [
  lambda{|uri| uri.host.length % 2 == 0 },
  /ample.org/,
  'bbc.co.uk',
])

RestClient.get('www.example.org', '/') # ===> Allowed
RestClient.get('bbc.co.uk', '/')       # ===> Allowed
RestClient.get('bbc.com', '/')         # ===> Allowed
RestClient.get('www.bbc.com', '/')     # ===> Failure
```

### Real requests can be allowed or disabled only within a block

Given a block, `WebMock.allow_net_connect!` and `WebMock.disable_net_connect!` apply their settings only while the block runs and return the block's value. When the block ends, even with an exception, WebMock restores the settings from before the call.

```ruby
WebMock.disable_net_connect!

WebMock.allow_net_connect! do
  Net::HTTP.get('www.something.com', '/')    # ===> /.+Something.+/
end

WebMock.disable_net_connect!(allow: 'www.example.org') do
  RestClient.get('www.example.org', '/')    # ===> Allowed
end

Net::HTTP.get('www.something.com', '/')    # ===> Failure
```

Settings changed inside the block, for example by another call to `WebMock.disable_net_connect!`, are undone as well. The settings are global, so other threads see them while the block runs, and blocks that overlap in different threads can restore each other's settings in the wrong order. Use the block form only where tests run one at a time in each process.

## Connecting on Net::HTTP.start

HTTP protocol has 3 steps: connect, request and response (or 4 with close). Most Ruby HTTP client libraries
treat connect as a part of request step, with the exception of `Net::HTTP` which
allows opening connection to the server separately to the request, by using `Net::HTTP.start`.

WebMock API was also designed with connect being part of request step, and it only allows stubbing
requests, not connections. When `Net::HTTP.start` is called, WebMock doesn't know yet whether
a request is stubbed or not. WebMock by default delays a connection until the request is invoked,
so when there is no request, `Net::HTTP.start` doesn't do anything.
**This means that WebMock breaks the Net::HTTP behaviour by default!**

To workaround this issue, WebMock offers `:net_http_connect_on_start` option,
which can be passed to `WebMock.allow_net_connect!` and `WebMock.disable_net_connect!` methods, i.e.

```ruby
WebMock.allow_net_connect!(net_http_connect_on_start: true)
```

With this setting, Net::HTTP opens a connection on `start`, even if a stub later handles the request or `disable_net_connect!` blocks it. To connect on start only for your test server, give its host name.

```ruby
WebMock.allow_net_connect!(net_http_connect_on_start: "www.example.com")
```

A host listed in `disallow:` prevents the connection on start. The request path is unknown at that point, so a URL with a path in `net_http_connect_on_start:` never matches. WebMock applies path-specific `disallow:` rules when the request is made. The `:selenium` rule also applies at request time, when the user agent is available.

## Setting Expectations

### Setting expectations in Test::Unit

```ruby
require 'webmock/test_unit'

stub_request(:any, "www.example.com")

uri = URI.parse('http://www.example.com/')
req = Net::HTTP::Post.new(uri.path)
req['Content-Length'] = 3

res = Net::HTTP.start(uri.host, uri.port) do |http|
  http.request(req, 'abc')
end

assert_requested :post, "http://www.example.com",
  headers: {'Content-Length' => 3}, body: "abc",
  times: 1    # ===> Success

assert_not_requested :get, "http://www.something.com"    # ===> Success

assert_requested(:post, "http://www.example.com",
  times: 1) { |req| req.body == "abc" }
```

### Expecting real (not stubbed) requests

```ruby
WebMock.allow_net_connect!

Net::HTTP.get('www.example.com', '/')    # ===> Success

assert_requested :get, "http://www.example.com"    # ===> Success
```

### Setting expectations in Test::Unit on the stub

```ruby
stub_get = stub_request(:get, "www.example.com")
stub_post = stub_request(:post, "www.example.com")

Net::HTTP.get('www.example.com', '/')

assert_requested(stub_get)
assert_not_requested(stub_post)
```

See [What an expectation on a stub counts](#what-an-expectation-on-a-stub-counts) for which requests these assertions count.


### Setting expectations in RSpec on `WebMock` module
 This style is borrowed from [fakeweb-matcher](http://github.com/pat/fakeweb-matcher)

```ruby
require 'webmock/rspec'

expect(WebMock).to have_requested(:get, "www.example.com").
  with(body: "abc", headers: {'Content-Length' => 3}).twice

expect(WebMock).not_to have_requested(:get, "www.something.com")

expect(WebMock).to have_requested(:post, "www.example.com").
  with { |req| req.body == "abc" }
# Note that the block with `do ... end` instead of curly brackets won't work!
# Why? See this comment https://github.com/bblimke/webmock/issues/174#issuecomment-34908908

expect(WebMock).to have_requested(:get, "www.example.com").
  with(query: {"a" => ["b", "c"]})

expect(WebMock).to have_requested(:get, "www.example.com").
  with(query: hash_including({"a" => ["b", "c"]}))

expect(WebMock).to have_requested(:get, "www.example.com").
  with(body: {"a" => ["b", "c"]},
    headers: {'Content-Type' => 'application/json'})
```

### Setting expectations in RSpec with `a_request`

```ruby
expect(a_request(:post, "www.example.com").
  with(body: "abc", headers: {'Content-Length' => 3})).
  to have_been_made.once

expect(a_request(:post, "www.something.com")).to have_been_made.times(3)

expect(a_request(:post, "www.something.com")).to have_been_made.at_least_once

expect(a_request(:post, "www.something.com")).
  to have_been_made.at_least_times(3)

expect(a_request(:post, "www.something.com")).to have_been_made.at_most_twice

expect(a_request(:post, "www.something.com")).to have_been_made.at_most_times(3)

expect(a_request(:any, "www.example.com")).not_to have_been_made

expect(a_request(:post, "www.example.com").with { |req| req.body == "abc" }).
  to have_been_made

expect(a_request(:get, "www.example.com").with(query: {"a" => ["b", "c"]})).
  to have_been_made

expect(a_request(:get, "www.example.com").
  with(query: hash_including({"a" => ["b", "c"]}))).to have_been_made

expect(a_request(:post, "www.example.com").
  with(body: {"a" => ["b", "c"]},
    headers: {'Content-Type' => 'application/json'})).to have_been_made
```

### Setting expectations in RSpec on the stub

```ruby
stub = stub_request(:post, "www.example.com")

# ... make requests ...

expect(stub).to have_been_requested.twice
expect(stub).to have_been_requested.once.with(body: {"a" => [1, 2, 3]})
expect(stub).to have_been_requested.once.with(body: {"a" => [4, 5, 6]})
```

Options and a block given to `with` take the same form as in `stub_request(...).with`. The expectation then counts only the requests that match both the stub and those conditions. The stub itself does not change.

### What an expectation on a stub counts

An expectation on a stub, such as `assert_requested(stub)` or `expect(stub).to have_been_requested`, counts the requests since the last `WebMock.reset!` or `WebMock.reset_executed_requests!` that match the stub's pattern. A matching request counts even if another stub answered it, if it was made before the stub was declared, or if it was made after the stub was removed with `remove_request_stub`.

```ruby
stub_any  = stub_request(:post, "www.example.com")
stub_body = stub_request(:post, "www.example.com").with(body: "abc")

Net::HTTP.post(URI("http://www.example.com"), "abc")    # answered by stub_body

expect(stub_body).to have_been_requested.once    # ===> Success
expect(stub_any).to have_been_requested.once     # ===> Success, as its pattern matches too
```

To make an expectation stricter, give the stub its own conditions, such as `with(body: "")` for requests without a body. In RSpec you can also add them to the expectation with `with`, as shown above. With `assert_requested`, pass the method and URL instead of the stub, for example `assert_requested(:post, "www.example.com", body: "")`. To count from zero, call `WebMock.reset_executed_requests!`.

WebMock may run a `with` block once for several identical requests and multiply the count, so keep such blocks free of side effects. To look at every request, use [`executed_requests`](#inspecting-the-requests-made).

### Reading a request body diff

If an expectation fails and one distinct request was made to the expected method and URL, WebMock can show how its body differed. For JSON, each line names the field or array position, for example `total: expected 10, got 12` or `items[3]: expected "SKU-4", got "SKU-5"`. When several values differ, WebMock shows both bodies if that takes no more space than listing the changes.

For multiline XML or plain text, use a string as the expected body. The diff shows the line numbers and the expected and recorded lines.

```diff
@@ -2 +2 @@
-  <count>10</count>
+  <count>11</count>
```

If several distinct requests could explain a failed expectation, WebMock lists the request history. You also get the history when a comparison is too large or the expected body uses a partial matcher such as `hash_including`. Use `WebMock.hide_body_diff!` to always show the history for failed expectations.

For an unregistered request, the diff appears beneath each matching method and URL in the stub list. WebMock skips the diff if it would need to call your URL or query matcher again.

### Inspecting the requests made

`WebMock.executed_requests` lists every request made since the last `WebMock.reset!` or `WebMock.reset_executed_requests!`, in the order they were made, including repeats. It lets you check what your code sent with plain Ruby.

```ruby
stub_request(:post, "www.example.com/orders")

Net::HTTP.post(URI("http://www.example.com/orders"), '{"name":"John"}', "Content-Type" => "application/json")

request = WebMock.executed_requests.last
request.method                   # ===> :post
request.uri.path                 # ===> "/orders"
request.headers["Content-Type"]  # ===> "application/json"
JSON.parse(request.body)         # ===> {"name" => "John"}
```

In RSpec, Minitest and Test::Unit you can call it as `executed_requests`, and it starts empty in every test. For example, to check which requests were made and in what order:

```ruby
expect(executed_requests.map { |request| request.uri.path }).to eq(["/orders", "/orders/1/confirm"])
```

A few things to know:

* The URI is normalized, with the port added and the query sorted, so compare its parts, such as `uri.host` or `uri.query_values`, rather than `uri.to_s`.
* The requests are copies, so changing them doesn't change what WebMock recorded.
* When a Curb, Patron or em-http-request request uploads a file or stream, its body is the uploaded bytes. WebMock reads them without moving the stream, from regular files, tempfiles, `StringIO` and gzip readers over those. Other streams, such as pipes, are listed with the stream's `to_s`.
* Multipart fields of a Curb PUT are listed with their `name`, `content`, `content_type`, `local_file` and `remote_file`. Files in a Typhoeus body given as an array are listed as `Pathname` objects.
* With these three clients, blocks given to `stub_request(...).with` and `after_request` callbacks still receive the original file or stream, not the bytes. With other clients, such as Net::HTTP and Excon, the stream is read when the request is made, and blocks and callbacks receive the bytes.
* An expectation on a stub, such as `assert_requested(stub)`, reuses the decision the stub made when the upload happened, so a stub block that checks the stream gives the same result in the expectation. If the stub never saw the request, because another stub answered first or the stub was declared later, the expectation checks the uploaded bytes, as `a_request(...)` and conditions given to the expectation's `with` always do.
* Depending on the HTTP client, requests that WebMock blocked because real connections are disabled may be listed too.

## Clearing stubs and request history

If you want to reset all current stubs and history of requests use `WebMock.reset!`. [Global stubs](#global-stubs) stay.

```ruby
stub_request(:any, "www.example.com")

Net::HTTP.get('www.example.com', '/')    # ===> Success

WebMock.reset!

Net::HTTP.get('www.example.com', '/')    # ===> Failure

assert_not_requested :get, "www.example.com"    # ===> Success
```

## Clearing request counters

If you want to reset **only** the counters and the list of executed requests, and keep the stubs, use `WebMock.reset_executed_requests!`

```ruby
stub  = stub_request(:get, "www.example.com")
stub2 = stub_request(:get, "www.example2.com")

Net::HTTP.get('www.example.com', '/')
Net::HTTP.get('www.example.com', '/')

Net::HTTP.get('www.example2.com', '/')

expect(stub).to have_been_requested.times(2)
expect(stub2).to have_been_requested.times(1)

WebMock.reset_executed_requests!

expect(stub).not_to have_been_requested
expect(stub2).not_to have_been_requested
```

## Global stubs

`WebMock.reset!` removes the stubs declared with `stub_request`, and `webmock/rspec`, `webmock/minitest`, `webmock/test_unit` and `webmock/cucumber` call it after every test or scenario. To answer some requests in every test, for example calls to a metrics service, declare a global stub once when the test suite starts:

```ruby
WebMock.globally_stub_request do |request|
  { status: 200, body: "{}" } if request.uri.host == "metrics.example.com"
end
```

WebMock calls the block with the request when it reaches the global stub. The block returns a response hash with the same keys as `to_return`, or `nil` to let other stubs handle the request. `WebMock.reset!` doesn't remove global stubs, and there is no way to remove only one, so declare each of them once, for example in RSpec's `before(:suite)`.

Global stubs are checked before the stubs declared with `stub_request`. To check a global stub after them instead, so a test can override it with its own stubs, declare it with `:after_local_stubs`:

```ruby
WebMock.globally_stub_request(:after_local_stubs) do |request|
  { status: 200, body: "{}" } if request.uri.host == "metrics.example.com"
end
```

Requests answered by a global stub are recorded like any other, so `a_request`, `assert_requested` and `executed_requests` include them.

## Disabling and enabling WebMock or only some http client adapters

```ruby
# Disable WebMock (all adapters)
WebMock.disable!

# Disable WebMock for all libs except Net::HTTP
WebMock.disable!(except: [:net_http])

# Enable WebMock (all adapters)
WebMock.enable!

# Enable WebMock for all libs except Patron
WebMock.enable!(except: [:patron])
```

Create a fresh client after disabling its adapter. An existing Excon, HTTPClient, Curb or Patron client created while WebMock was enabled can keep intercepting requests, including after RSpec finishes.

## Matching requests

An executed request matches stubbed request if it passes following criteria:

- When request URI matches stubbed request URI string, Regexp pattern or RFC 6570 URI Template
- And request method is the same as stubbed request method or stubbed request method is :any
- And request body is the same as stubbed request body or stubbed request body is not specified
- And request headers match stubbed request headers, or stubbed request headers match a subset of request headers, or stubbed request headers are not specified
- And request proxy matches stubbed request proxy pattern (Hash, String, Regexp, or nil), or stubbed request proxy is not specified
- And request matches provided block or block is not provided

## Precedence of stubs

Always the last declared stub matching the request will be applied i.e:

```ruby
stub_request(:get, "www.example.com").to_return(body: "abc")
stub_request(:get, "www.example.com").to_return(body: "def")

Net::HTTP.get('www.example.com', '/')    # ====> "def"
```

[Global stubs](#global-stubs) are checked before these stubs, or after them when declared with `:after_local_stubs`.

## Matching URIs

WebMock will match all different representations of the same URI.

I.e all the following representations of the URI are equal:

```ruby
"www.example.com"
"www.example.com/"
"www.example.com:80"
"www.example.com:80/"
"http://www.example.com"
"http://www.example.com/"
"http://www.example.com:80"
"http://www.example.com:80/"
```

The following URIs with userinfo are also equal for WebMock

```ruby
"a b:pass@www.example.com"
"a b:pass@www.example.com/"
"a b:pass@www.example.com:80"
"a b:pass@www.example.com:80/"
"http://a b:pass@www.example.com"
"http://a b:pass@www.example.com/"
"http://a b:pass@www.example.com:80"
"http://a b:pass@www.example.com:80/"
"a%20b:pass@www.example.com"
"a%20b:pass@www.example.com/"
"a%20b:pass@www.example.com:80"
"a%20b:pass@www.example.com:80/"
"http://a%20b:pass@www.example.com"
"http://a%20b:pass@www.example.com/"
"http://a%20b:pass@www.example.com:80"
"http://a%20b:pass@www.example.com:80/"
```

or these

```ruby
"www.example.com/my path/?a=my param&b=c"
"www.example.com/my%20path/?a=my%20param&b=c"
"www.example.com:80/my path/?a=my param&b=c"
"www.example.com:80/my%20path/?a=my%20param&b=c"
"http://www.example.com/my path/?a=my param&b=c"
"http://www.example.com/my%20path/?a=my%20param&b=c"
"http://www.example.com:80/my path/?a=my param&b=c"
"http://www.example.com:80/my%20path/?a=my%20param&b=c"
```

If you provide Regexp to match URI, WebMock will try to match it against every valid form of the same url.

I.e `/my path/` will match `www.example.com/my%20path` because it is equivalent of `www.example.com/my path`

## Matching with URI Templates

If you use [Addressable::Template](https://github.com/sporkmonger/addressable#uri-templates) for matching, then WebMock will defer the matching rules to Addressable, which complies with [RFC 6570](http://tools.ietf.org/html/rfc6570).

If you use any of the WebMock methods for matching query params, then Addressable will be used to match the base URI and WebMock will match the query params.  If you do not, then WebMock will let Addressable match the full URI.

## Matching headers

WebMock will match request headers against stubbed request headers in the following situations:

1. Stubbed request has headers specified and request headers are the same as stubbed headers <br/>
i.e stubbed headers: `{ 'Header1' => 'Value1', 'Header2' => 'Value2' }`, requested: `{ 'Header1' => 'Value1', 'Header2' => 'Value2' }`

2. Stubbed request has headers specified and stubbed request headers are a subset of request headers <br/>
i.e stubbed headers: `{ 'Header1' => 'Value1'  }`, requested: `{ 'Header1' => 'Value1', 'Header2' => 'Value2' }`

3. Stubbed request has no headers <br/>
i.e stubbed headers: `nil`, requested: `{ 'Header1' => 'Value1', 'Header2' => 'Value2' }`

WebMock compares header names ignoring case. String keys preserve underscores, so `"X-Api_Key"` and `"X-Api-Key"` are distinct headers. Symbol keys use Ruby shorthand, so `:content_type` means `Content-Type`. These rules apply to request stubs, assertions and stubbed responses.

To specify a literal underscore, write `{ "api_key" => "value" }`. Ruby treats `{ "api_key": "value" }` as a symbol key. When setting headers in your HTTP client, use `"Content-Type"` for the standard header. Some clients send `:content_type` as a literal `content_type` header.

## Recording real requests and responses and replaying them later

To record your application's real HTTP interactions and replay them later in tests you can use [VCR](https://github.com/vcr/vcr) with WebMock.

## Request callbacks

#### WebMock can invoke callbacks stubbed or real requests:

```ruby
WebMock.after_request do |request_signature, response|
  puts "Request #{request_signature} was made and #{response} was returned"
end
```

#### invoke callbacks for real requests only and except requests made with Patron

```ruby
WebMock.after_request(except: [:patron],
                      real_requests_only: true) do |req_signature, response|
  puts "Request #{req_signature} was made and #{response} was returned"
end
```

#### Callbacks and Net::HTTP streaming

A callback that runs for real Net::HTTP requests makes WebMock read the whole response body before it calls the block given to `request`, so the callback gets all of it. Without such a callback, the block gets the response while Net::HTTP reads it, as without WebMock, so it can read the body in chunks. WebMock decides this when the request is sent, so a callback registered while a request with a block is in flight doesn't get that response. Callbacks stay registered across tests, so one added in an earlier test turns streaming off in later tests too. To keep a callback away from Net::HTTP, register it with `except: [:net_http]`.

#### Removing callbacks

Callbacks stay registered after `WebMock.reset!`, so a callback added in one test keeps running in later ones. To remove all callbacks, call:

```ruby
WebMock.reset_callbacks
```

This also removes callbacks registered by other libraries, such as VCR, so prefer registering your callbacks once, for example in your test helper.

## Bugs and Issues

Please submit them here [http://github.com/bblimke/webmock/issues](http://github.com/bblimke/webmock/issues)

## Issue triage [![Open Source Helpers](https://www.codetriage.com/bblimke/webmock/badges/users.svg)](https://www.codetriage.com/bblimke/webmock)

You can contribute by triaging issues which may include reproducing bug reports or asking for vital information, such as version numbers or reproduction instructions. If you would like to start triaging issues, one easy way to get started is to [subscribe to webmock on CodeTriage](https://www.codetriage.com/bblimke/webmock).

## Suggestions

If you have any suggestions on how to improve WebMock please send an email to the mailing list [groups.google.com/group/webmock-users](http://groups.google.com/group/webmock-users)

I'm particularly interested in how the DSL could be improved.

## Development

In order to work on Webmock you first need to fork and clone the repo.
Please do any work on a dedicated branch and rebase against master
before sending a pull request.

## Credits

The initial lines of this project were written during New Bamboo [Hack Day](http://blog.new-bamboo.co.uk/2009/11/13/hackday-results)
Thanks to my fellow [Bambinos](http://new-bamboo.co.uk/) for all the great suggestions!

People who submitted patches and new features or suggested improvements. Many thanks to these people:

* Ben Pickles
* Mark Evans
* Ivan Vega
* Piotr Usewicz
* Nick Plante
* Nick Quaranto
* Diego E. "Flameeyes" Pettenò
* Niels Meersschaert
* Mack Earnhardt
* Arvicco
* Sergio Gil
* Jeffrey Jones
* Tekin Suleyman
* Tom Ward
* Nadim Bitar
* Myron Marston
* Sam Phillips
* Jose Angel Cortinas
* Razic
* Steve Tooke
* Nathaniel Bibler
* Martyn Loughran
* Muness Alrubaie
* Charles Li
* Ryan Bigg
* Pete Higgins
* Hans de Graaff
* Alastair Brunton
* Sam Stokes
* Eugene Bolshakov
* James Conroy-Finn
* Salvador Fuentes Jr
* Alex Rothenberg
* Aidan Feldman
* Steve Hull
* Jay Adkisson
* Zach Dennis
* Nikita Fedyashev
* Lin Jen-Shin
* David Yeu
* Andreas Garnæs
* Roman Shterenzon
* Chris McGrath
* Stephen Celis
* Eugene Pimenov
* Albert Llop
* Christopher Pickslay
* Tammer Saleh
* Nicolas Fouché
* Joe Van Dyk
* Mark Abramov
* Frank Schumacher
* Dimitrij Denissenko
* Marnen Laibow-Koser
* Evgeniy Dolzhenko
* Nick Recobra
* Jordan Elver
* Joe Karayusuf
* Paul Cortens
* jugyo
* aindustries
* Eric Oestrich
* erwanlr
* Ben Bleything
* Jon Leighton
* Ryan Schlesinger
* Julien Boyer
* Kevin Glowacz
* Hans Hasselberg
* Andrew France
* Jonathan Hyman
* Rex Feng
* Pavel Forkert
* Jordi Massaguer Pla
* Jake Benilov
* Tom Beauvais
* Mokevnin Kirill
* Alex Grant
* Lucas Dohmen
* Bastien Vaucher
* Joost Baaij
* Joel Chippindale
* Murahashi Sanemat Kenichi
* Tim Kurvers
* Ilya Vassilevsky
* gotwalt
* Leif Bladt
* Alex Tomlins
* Mitsutaka Mimura
* Tomy Kaira
* Daniel van Hoesel
* Ian Asaff
* Ian Lesperance
* Matthew Horan
* Dmitry Gutov
* Florian Dütsch
* Manuel Meurer
* Brian D. Burns
* Riley Strong
* Tamir Duberstein
* Stefano Uliari
* Alex Stupakov
* Karen Wang
* Matt Burke
* Jon Rowe
* Aleksey V. Zapparov
* Praveen Arimbrathodiyil
* Bo Jeanes
* Matthew Conway
* Rob Olson
* Max Lincoln
* Oleg Gritsenko
* Hwan-Joon Choi
* SHIBATA Hiroshi
* Caleb Thompson
* Theo Hultberg
* Pablo Jairala
* Insoo Buzz Jung
* Carlos Alonso Pérez
* trlorenz
* Alexander Simonov
* Thorbjørn Hermanse
* Mark Lorenz
* tjsousa
* Tasos Stathopoulos
* Dan Buettner
* Sven Riedel
* Mark Lorenz
* Dávid Kovács
* fishermand46
* Franky Wahl
* ChaYoung You
* Simon Russell
* Steve Mitchell
* Mattias Putman
* Zachary Anker
* Emmanuel Sambo
* Ramon Tayag
* Johannes Schlumberger
* Siôn Le Roux
* Matt Palmer
* Zhao Wen
* Krzysztof Rygielski
* Magne Land
* yurivm
* Mike Knepper
* Charles Pence
* Alexey Zapparov
* Pablo Brasero
* Cedric Pimenta
* Michiel Karnebeek
* Alex Kestner
* Manfred Stienstra
* Tim Diggins
* Gabriel Chaney
* Chris Griego
* Taiki Ono
* Jonathan Schatz
* Jose Luis Honorato
* Aaron Kromer
* Pavel Jurašek
* Jake Worth
* Gabe Martin-Dempesy
* Michael Grosser
* Aleksei Maridashvili
* Ville Lautanala
* Koichi ITO
* Jordan Harband
* Tarmo Tänav
* Joe Marty
* Chris Thomson
* Vít Ondruch
* George Ulmer
* Christof Koenig
* Chung-Yi Chi
* Olexandr Hoshylyk
* Janko Marohnić
* Pat Allan
* Rick Song
* NARUSE, Yui
* Piotr Boniecki
* Olia Kremmyda
* Michał Matyas
* Matt Brictson
* Kenny Ortmann
* redbar0n
* Lukas Pokorny
* Arkadiy Tetelman
* Kazato Sugimoto
* Olle Jonsson
* Pavel Rosický
* Geremia Taglialatela
* Koichi Sasada
* Yusuke Endoh
* Grey Baker
* SoonKhen OwYong
* Pavel Valena
* Adam Sokolnicki
* Jeff Felchner
* Eike Send
* Claudio Poli
* Csaba Apagyi
* Frederick Cheung
* Fábio D. Batista
* Andriy Yanko
* y-yagi
* Rafael França
* George Claghorn
* Alex Junger
* Orien Madgwick
* Andrei Sidorov
* Marco Costa
* Ryan Davis
* Brandur
* Samuel Williams
* Patrik Ragnarsson
* Alex Coomans
* Vesa Laakso
* John Hawthorn
* guppy0356
* Thilo Rusche
* Andrew Stuntz
* Lucas Uyezu
* Bruno Sutic
* Ryan Kerr
* Adam Harwood
* Ben Koshy
* Jesse Bowes
* Marek Kasztelnik
* ce07c3
* Jun Jiang
* Oleksiy Kovyrin
* Matt Larraz
* Tony Schneider
* Niklas Hösl
* Johanna Hartmann
* Alex Vondrak
* Will Storey
* Eduardo Hernandez
* ojab
* Giorgio Gambino
* Timmitry
* Michael Fairley
* Ray Zane
* Go Sueyoshi
* Cedric Sohrauer
* Akira Matsuda
* Mark Spangler
* Henrik Nyh
* Yoann Lecuyer
* Lucas Arnaud
* Marc Rohloff
* inkstak
* Yuki Inoue
* Brandon Weaver
* Josh Nichols
* Ricardo Trindade
* Earlopain
* James Brown
* Kazuhiro NISHIYAMA
* Étienne Barrié
* Matt Brown
* Victor Maslov
* Gio Lodi
* Ryan Brooks
* Jacob Frautschi
* Christian Schmidt
* Rodrigo Argumedo
* Patrick Jaberg
* Oleg
* Mikhail Doronin
* Christoph Rieß
* Erik Berlin
* Josch Bockler
* Leslie Hoare
* Chris Gunther
* hikmetba-bit
* Daniel Pepper
* Christian Bruckmayer
* Chris
* Jan Graichen
* Olivier Brisse
* Henry Blyth
* Sébastien S.
* Euisan Kim
* Alex
* Andy Williams
* Tim Mertens
* Mike Taylor
* James Rodovich
* Michael Spiz
* Tom Brammar
* Benoit Tigeot
* nightpool
* Andrii Furmanets
* thoran
* Julik Tarkhanov
* Bob Aman
* AmeenKhan12345
* Andrew K. Fader
* Yang Bai
* Hamza Tarar
* John Gallagher
* Yegor Bugayenko
* Todd Fisher
* bdewater
* Eduardo Afonso
* Adam Beneš

For a full list of contributors you can visit the
[contributors](https://github.com/bblimke/webmock/contributors) page.

## Background

Thank you Fakeweb! This library was inspired by [FakeWeb](https://github.com/chrisk/fakeweb).
I imported some solutions from that project to WebMock. I also copied some code i.e Net:HTTP adapter.
Fakeweb architecture unfortunately didn't allow me to extend it easily with the features I needed.
I also preferred some things to work differently i.e request stub precedence.

## Copyright

Copyright (c) 2009-2010 Bartosz Blimke. See LICENSE for details.
