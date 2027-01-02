# Changelog

# Unreleased

## Upgrading from 6.0

Scan the questions below, including the VCR section if you use cassettes. If none apply, you should be able to upgrade without changing your tests.

### Does a request or a stub use the same query parameter twice?

Suppose your app requests `?sort=country&sort=name`, but your stub expects only `?sort=name`. With the default settings, that test passed in 6.0 because WebMock kept only the last value. It also passed the other way around: a stub with both values matched a request that sent only the last one.

In 7.0, an exact match requires the same values in the same order. If your app should send both, write `with(query: "sort=country&sort=name")`. If it should send only one, keep the single-value stub and check why the app sent two.

### Do your query or form field names contain a space or a plus sign?

If your app sends `?first+name=Sam`, WebMock 6.0 looked for a field named `"first+name"`. In 7.0, both `first+name` and `first%20name` mean `"first name"`. Use `with(query: {"first name" => "Sam"})` for that request. The same rule applies to URL-encoded form bodies.

If the field name really is `"first+name"`, keep the plus sign in the Ruby hash and make sure your app sends `first%2Bname=Sam`. In regular expressions and URI templates, use `%20` for a space and `%2B` for a literal plus.

Check any `allow:` and `disallow:` rules that match these URLs. For example, a rule blocking `https://example.com/?first%2Bname=Sam` no longer blocks `https://example.com/?first+name=Sam`.

### Does your query contain an array of hashes, such as `items: [{id: "1"}, {id: "2"}]`?

In 6.0, moving `page` before `items` in a stub could make it miss the same request. In 7.0, either order matches. The order of the items themselves still matters. If you have two stubs that differ only in where you wrote `page`, both can now match and the one you declared last supplies the response.

### Does a request use indexed query parameters, such as `?street[0]=foo&street[1]=bar`?

In 6.0, WebMock recorded that request as `?street[]=bar&street[]=foo`: the indexes were dropped and the values sorted, so a stub or assertion naming `street[1]` could not match, and one naming the array could match values in the wrong order. In 7.0 the indexes are preserved. Both `with(query: {"street[0]" => "foo", "street[1]" => "bar"})` and `with(query: {street: ["foo", "bar"]})` match that request, and `hash_including("street[1]" => "bar")` matches it partially. The order of `street[]=` values now matters too. Form body matching is unchanged. If you use VCR, cassettes recorded with indexed parameters may need re-recording, as the recorded URL keeps its indexes.

### Do you use `at_most_times` or `at_least_times` in a negative request assertion?

In 6.0, `expect(a_request(:get, url)).not_to have_been_made.at_most_times(1)` passed when your app made zero matching requests. In 7.0 it passes only when your app makes two or more. If you meant “my app should never call this URL,” drop the count and use `expect(a_request(:get, url)).not_to have_been_made`.

### Do your tests use URLs with a fragment, such as `/docs#install`?

In 6.0, some HTTP clients let you stub `/docs#install` and `/docs#usage` separately. In 7.0, WebMock treats both as requests for `/docs`. If you keep both stubs, the one you declared last answers both requests. An assertion for either URL counts both requests. Use one stub for `/docs` and check the fragment separately where your app builds the link.

Check regular expressions and lambdas in stubs and in `allow:` and `disallow:` rules too. They now see the URL without the fragment. For example, `disallow: /docs#install/` can let a real request through. To block requests to that page, match `/docs` without the fragment.

### Do any stubs or assertions use uppercase letters in `HTTP://` or `HTTPS://`?

In 6.0, `assert_not_requested(:get, "HTTPS://example.com/orders")` could pass even when your app requested `https://example.com/orders`. In 7.0, WebMock counts that request and the assertion fails. A stub written with uppercase letters can now answer the request too.

### Does a stub pass a lambda to `to_return(exception: ...)`?

In 6.0, WebMock ignored the lambda, so the caller could receive a successful response even when the stub was meant to raise. In 7.0, WebMock calls the lambda for each request. If your test expects success for some requests, return `nil` for those requests. The lambda receives the request as an argument, so use `->(_request) { ... }` if you don't need it.

### Do you pass arrays, `nil`, or nested hashes to the `httpclient` gem as query parameters?

For example, HTTPClient can send `{"tag" => ["red", "blue"]}` as `?tag=red&tag=blue`. In 6.0, WebMock recorded that request as `?tag[]=red&tag[]=blue`, so a stub with brackets passed. In 7.0, WebMock records the URL HTTPClient actually sends. Update that stub to `with(query: "tag=red&tag=blue")`. If you pass `nil` or nested hashes, check the query string in the failure message when updating your stub.

### Do you use `hash_excluding` to match a query?

A stub with `with(query: hash_excluding(status: "paid"))` now matches `/orders`. That URL has no `status` at all. In 6.0 WebMock skipped the stub whenever the URL had no query string. If you also have a general stub for `/orders`, the one you declared last now supplies the response.

There is a second case if the request repeats the parameter. For `?status=open&status=paid`, WebMock used to see just `"paid"`, so the stub rejected the request. In 7.0 it compares the full sequence of values. That sequence is different from the single value `"paid"`, so the stub matches. An assertion with the same matcher counts that request too.

### Do you use numbers or booleans in `hash_including` or `hash_excluding` for form bodies?

In 6.0, a stub with `with(body: hash_excluding(page: 2))` could answer a request that sent `page=2`. WebMock compared the number `2` with the form value `"2"` and treated them as different. In 7.0 that stub rejects the request. If you want the stub to answer requests for page 2, use `with(body: hash_including(page: 2))`.

### Do your body or query matchers use integer keys or symbol values?

Suppose your stub uses `with(body: hash_excluding(status: :active))` and your app sends the JSON body `{"status":"active"}`. In 6.0 the stub could answer that request because WebMock treated `:active` and `"active"` as different values. In 7.0 the stub rejects it. If the test needs a response for active users too, give that case its own stub.

The same applies to integer keys. For example, `hash_excluding(1 => "paid")` now rejects `{"1":"paid"}`. If a pattern uses both `1` and `"1"` as keys, WebMock treats them as one key and keeps the last value.

### Do you match query or form fields with names such as `prénom`?

In 6.0, a stub looking for `{"prénom" => "Zoé"}` could miss a URL-encoded field even when the name and value looked identical. WebMock now reads a valid UTF-8 field name with the same encoding as the Ruby string in your test. A stub requiring that name and value now matches, and a stub excluding them now rejects the request. If you wrote `"prénom".b` to make the old test pass, change it to `"prénom"`.

### Do you use `:dot` notation and match a form field with an empty name?

If you used `with(body: {nil => "1"})` to match the form body `=1`, use `with(body: {"" => "1"})` in 7.0.

### Do you pass a hash with string keys to `to_return_json`?

If you load stub responses with `JSON.parse` or `YAML.load_file`, check any tests that expect a `null` body or missing headers. In 6.0, `to_return_json` ignored `"body"` and `"headers"`. In 7.0 it uses both. If you meant to return JSON `null`, use `to_return_json(body: nil)`.

### Do you stub redirects for `Curl::Easy`?

If a stub for `http://example.com/old` returns `Location: /new` and your client follows redirects, stub `http://example.com/new` as the destination. WebMock 6.0 tried to request `http://new/` instead. To redirect to another host, give the full URL in `Location`. Curb treats `www.example.org/new` as a path on the current host.

### Do you stub redirects in Patron or check `response.url` on a stubbed response?

If your stub for `/old` returned a 302 pointing to `/new`, WebMock 6.0 returned the 302 to your code. In 7.0, Patron follows it when your session allows redirects. If your test expects the final response, stub `/new` too. Without that stub, the test can fail with an unregistered request or contact the real destination if your suite allows network connections.

If the 302 itself is what you want to test, set `session.max_redirects = 0`. Also check any expectation on `response.url`: a stubbed response used to return `""` there. It now returns the URL, even for requests that never redirect.

### Do you build a `WebMock::RequestSignature` to compare with a recorded request?

In 6.0, two signatures could be equal when their method, URL, headers and body matched. In 7.0, WebMock compares proxy information too. If your test only checks which URL your code called, compare `request.uri` directly. If headers or the body matter to that test, include them in the assertion too.

### If you use VCR

By default, VCR uses the request URL to find a recording. For example, if your code sends `?sort=country&sort=name` but the cassette contains only `?sort=name`, re-record that cassette. Also check cassettes for the HTTPClient query changes above.

If your app sent `?first+name=Sam`, WebMock 6.0 recorded `?first%2Bname=Sam`. In 7.0 that recording matches a literal plus sign. Re-record the cassette if the field name contains a space.

If a cassette recorded a request to `https://example.com/docs#install`, WebMock now reports `https://example.com/docs` to VCR. Remove `#install` from the recorded request URI or re-record the cassette.

If a query includes an array of hashes such as `items[][id]=1&items[][id]=2`, WebMock may now record the other parameters in a different order. For example, a 6.0 cassette can have `f[z]=1&f[a]=2` where 7.0 records `f[a]=2&f[z]=1`. If replay fails because the stored URL differs only in this ordering, re-record that cassette. The same applies if you use Typhoeus with a form body given as a hash and VCR matches on the request body.

If Patron follows a redirect, check that the cassette includes the destination too. When a matching recording is missing, replay can fail. With `:new_episodes`, VCR can send a real request and add it to the cassette.

## New features

* Support Ruby 4.1

    If you use Patron or em-http-request, see [the Ruby 4.1 setup notes](README.md#using-patron-or-em-http-request-on-ruby-41).

* Match requests by the proxy configured on the HTTP client (#753, #1126)

    Use `with(proxy: "proxy.example.com:3128")` to check that your code sets a proxy, or `with(proxy: nil)` to check that it leaves the proxy unset. This works with Net::HTTP, Excon, Patron, Curb and Typhoeus. WebMock ignores proxies these clients read from the environment. A wrapper such as Faraday can read the environment itself and pass the proxy explicitly.

    Thanks to [nialbima](https://github.com/nialbima) for the original patch.

## Fixes that can fail a spec

* Accept string keys in `to_return_json` and `and_return_json` (#1182)

    `to_return_json("body" => {id: 1}, "headers" => {"X-Page" => "2"})` now returns `{"id":1}` with the `X-Page` header. Previously it returned `null` and omitted the header.

    Thanks to [Eduardo Afonso](https://github.com/eduardo-afonsojr) for the fix.

* Decode `+` as a space in query parameter names and URL-encoded form field names (#1180)

    WebMock already treated `+` as a space in values. It now does the same for names, so `first+name=Sam+Lee` matches `{"first name" => "Sam Lee"}`. A `+` in the URL path still means a literal plus.

    Thanks to [baimocn](https://github.com/baimocn) for the fix.

* Ignore URL fragments when matching and counting requests (#1178)

    HTTP clients leave the fragment out of the request they send to the server. WebMock now matches a stub for `https://example.com/docs#install` with a request for `https://example.com/docs` across HTTP clients. This also works with `Addressable::Template`. An encoded `%23` in the path or query still matters when matching.

    Thanks to [baimocn](https://github.com/baimocn) for the fix.

* Match numbers and booleans in form bodies with `hash_including` and `hash_excluding` (#1179)

    WebMock now compares these values as strings in URL-encoded forms, including inside nested hashes and arrays. For example, `with(body: {item: hash_including(id: 1, active: true)})` matches `item[id]=1&item[active]=true`. For JSON bodies, WebMock still distinguishes `1` from `"1"`.

    Thanks to [EZA2405](https://github.com/EZA2405) for the fix.

* Respect minimum and maximum counts in negative request assertions (#1177)

    For example, `assert_not_requested(:get, url, at_least_times: 3)` now passes after one or two matching requests and fails on the third. Previously it failed on the first request. The same fix applies to RSpec's negated request matchers.

    Thanks to [Eduardo Afonso](https://github.com/eduardo-afonsojr) for the fix.

* Match integer keys in body and query hashes (#1172)

    `with(body: {1 => "paid"})` now matches the JSON body `{"1":"paid"}`. JSON object keys are strings, even when the Ruby hash used to build the request has integer keys.

    Thanks to [Eduardo Afonso](https://github.com/eduardo-afonsojr) for the fix.

* Match symbol values in body and query patterns (#1173)

    `with(body: {status: :active})` now matches both the JSON body `{"status":"active"}` and the form body `status=active`. This also works inside matchers. For example, `with(query: hash_including(status: :active))` matches `?status=active&page=2`.

    Thanks to [Eduardo Afonso](https://github.com/eduardo-afonsojr) for the fix.

* Match HTTP and HTTPS URLs regardless of how the scheme is capitalized (#1169)

    A stub for `HTTPS://example.com/orders` now matches `https://example.com/orders`. It still requires HTTPS.

    Thanks to [eduardo-afonsojr](https://github.com/eduardo-afonsojr) for the fix.

* Match query parameters in any key order when one contains an array of hashes (#1170)

    A stub with `with(query: {page: "3", items: [{id: "1"}, {id: "2"}]})` now matches `?items[][id]=1&items[][id]=2&page=3`. Reversing the two IDs in the request makes the stub miss.

    Thanks to [eduardo-afonsojr](https://github.com/eduardo-afonsojr) for the fix.

* Raise the exception returned by a response lambda (#1171)

    With `to_return(exception: ->(request) { IOError.new(request.body) })`, each request now raises an `IOError` with that request's body as its message. The lambda can also return an exception class, a string to raise as a `StandardError`, or `nil` to return the stubbed response.

    Thanks to [eduardo-afonsojr](https://github.com/eduardo-afonsojr) for the fix.

* Follow relative redirects in `Curl::Easy` (#1168)

    WebMock now resolves each redirect against the URL that returned it. For example, a redirect from `/orders/old` to `new` requests `/orders/new`. If the `Location` header is empty, both `Curl::Easy` and `Curl::Multi` return the original response.

    Thanks to [vikashagarwal](https://github.com/vikashagarwal) for the relative redirect fix.

* Replay the final response when a curl recording starts with an informational response (#1174, #1175)

    If a recording begins with `103 Early Hints` and ends with `200 OK`, WebMock now returns the 200 response and its body. Previously it returned an empty 103 response.

    Thanks to [Eduardo Afonso](https://github.com/eduardo-afonsojr) for the fix and [Adam Beneš](https://github.com/jusbenny0) for the HTTP/2 regression spec.

* Follow stubbed redirects in Patron (#1071, #1157)

    If your code calls `session.get("/old")` and your stub returns a 302 with `Location: /new`, Patron now requests `/new`. Previously WebMock returned the 302 immediately. Stub `/new` as well if your test checks the final response. To check the 302 itself, set `session.max_redirects = 0`.

    If both URLs are stubbed, WebMock records two requests and runs `after_request` for each one. If `/new` has no stub and real connections are allowed, Patron requests it over the network. With VCR, a cassette that contains only the 302 can fail to replay. In `:new_episodes` mode, VCR can send and record the request to `/new`.

    After a 302 from a POST, some versions of Patron and libcurl send another POST with an empty body. Others send a GET. Use the method shown in the error when stubbing the destination.

    Patron’s `response.url` now returns the URL of the final response. Previously it returned an empty string for stubbed requests, even when there was no redirect.

    Thanks to [babyakd](https://github.com/babyakd) for the fix.

* Match requests without a query string when a stub uses `hash_excluding` (#1165)

    `with(query: hash_excluding(status: "paid"))` now matches `/orders` as well as `/orders?status=open`. Previously it skipped `/orders`. If you declared this stub after another stub for `/orders`, it can now supply the response. Assertions using the same matcher also count requests without a query string.

    Thanks to [jusbenny0](https://github.com/jusbenny0) for the fix.

* Match UTF-8 parameter names in form bodies and query hashes (#1164)

    A stub with `body: {"prénom" => "Zoé"}` now matches a URL-encoded form sent with that field name. For a query containing that field, `hash_including("prénom" => "Zoé")` now matches and `hash_excluding("prénom" => "Zoé")` now rejects the request. If your stub used `"prénom".b` as a workaround, remove the `.b`.

    Thanks to [vikashagarwal](https://github.com/vikashagarwal) for the fix.

* Require every value when matching repeated query keys (#490)

    A stub for `?sort=country&sort=name` now requires both values in that order. Previously it also matched a request for just `?sort=name`. Use the URL or `with(query: "sort=country&sort=name")` to match repeated keys. Request history and failure messages show both values.

    For `?sort=country&sort=name`, WebMock sees both values. A stub using `hash_including(sort: "name")` used to match because WebMock saw only the last value. It now skips that request. A stub using `hash_excluding(sort: "name")` now matches it. Both matchers still behave as before for `?sort=name` alone.

    If VCR matches requests by URL, check older cassettes for requests like `?sort=country&sort=name`. With WebMock's default settings, the cassette stored only `?sort=name`. Re-record affected cassettes. In `:new_episodes` mode, VCR can send a real request when it cannot find a recording.

    Thanks to [alexandergitter](https://github.com/alexandergitter) for the report.

* Match query arguments the way HTTPClient sends them (#490)

    When HTTPClient sends `get(url, {"tag" => ["red", "blue"]})` as `?tag=red&tag=blue`, WebMock now records that URL. Previously it recorded `?tag[]=red&tag[]=blue`. Update affected stubs to `with(query: "tag=red&tag=blue")` and re-record VCR cassettes that match on the old URI.

    On HTTPClient versions that expand arrays, `{"tag" => ["red"]}` gives `?tag=red`. A `nil` value gives `?tag=`. If you pass a nested hash as a value, HTTPClient sends its Ruby string representation as one parameter. WebMock now matches that value too.

## Bug fixes

* Accept query parameters with an empty name (#1176)

    A request to `/search?q=a&=b` used to raise an error before WebMock could check its stubs. WebMock now reads `=b` as a parameter with the name `""` and the value `"b"`. A stub for that URL still requires both parameters.

    Thanks to [vikashagarwal](https://github.com/vikashagarwal) for the fix.

* Return the request stub from `to_rack` (#1167)

    You can now save `stub = stub_request(:get, url).to_rack(app)` and call `assert_requested(stub)` after the request. Previously, `to_rack` returned an internal array and the assertion raised `ArgumentError`.

    Thanks to [vikashagarwal](https://github.com/vikashagarwal) for the fix.

# 6.0.0

## Fixes that can fail a spec

* RSpec now enables WebMock as soon as you require `webmock/rspec` (#767)

    Previously, `webmock/rspec` enabled WebMock just before the suite ran, so a `Net::HTTP` subclass your app defined during boot sent real requests even when a stub matched. Require `webmock/rspec` before loading the app so WebMock intercepts them.

    **If your app makes a request during boot**, an unstubbed request can now stop RSpec from loading. Use `WebMock.stub_request` before loading the app, or allow the host just for boot:

    ```ruby
    WebMock.disable_net_connect!(allow: "config.example.com") { require_relative "../config/environment" }
    ```

    Boot requests count toward the first example, and boot stubs are still available to it. Call `WebMock.reset!` after loading the app if you want the examples to start with an empty request history and no ordinary stubs.

    **If you disable an adapter or send requests after RSpec finishes**, create a fresh Excon, HTTPClient, Curb or Patron client. Instances created during boot can keep using WebMock. For embedded RSpec runners, see the [RSpec setup notes](README.md#rspec).

    Thanks to [collimarco](https://github.com/collimarco) for the report.

* Net::HTTP now decompresses stubbed gzip and deflate responses as it does real responses (#1002)

    With `to_return(body: Zlib.gzip("hello"), headers: {"Content-Encoding" => "gzip"})`, `Net::HTTP.get(uri)` now returns `"hello"` and the response no longer carries the `Content-Encoding` header. Previously WebMock returned the compressed bytes.

    If your code sets `Accept-Encoding` explicitly, Net::HTTP returns the compressed bytes unless you set `response.decode_content = true` before reading the body. If your test used `Zlib.gunzip(Net::HTTP.get(uri))` to compensate for the old behavior, remove the extra `gunzip`.

    If a stub or VCR cassette labels plain text as gzip (for example, output saved with `curl --compressed -is`), decoding can now raise `Zlib::DataError: incorrect header check`. Remove the stale `Content-Encoding` header or supply compressed bytes.

    Thanks to [bdewater](https://github.com/bdewater) for the report.

# 5.1.1

* Replay HTTP/2 and HTTP/3 responses saved with `curl -is` (#1158)

    You can pass the saved file directly to `to_return(File.open("response.txt", "rb"))`. Previously, a status line such as `HTTP/2 200` raised `Net::HTTPBadResponse`.

    Thanks to [AnshulDesai](https://github.com/AnshulDesai) for the patch.

* Support `stream.sized?` on stubbed Patron 1.2 responses (#1159)

    If your code calls `stream.sized?` to check whether the response length is known, it now gets the same result from a stub as from a real response. Previously, the stub raised `NoMethodError`.

    Thanks to [AnshulDesai](https://github.com/AnshulDesai) for the patch.

* Allow projects using `hashdiff` 2.x to install WebMock (#1160)

    Previously, WebMock required a version below 2. Projects using `hashdiff` 1.x can keep their current version.

    Thanks to [randikabanura](https://github.com/randikabanura) for the patch.

# 5.1.0

* Allow Selenium driver requests while keeping other real requests blocked (#783)

    Use `WebMock.disable_net_connect!(allow: :selenium)` for a local driver on a dynamic port or a remote Grid. WebMock allows requests whose `User-Agent` starts with `selenium/`. Previously, allowing all of localhost to reach a driver on a dynamic port also let requests through to other local services.

    For local drivers, use `selenium-webdriver` 4.55.0 or newer. With older versions, WebMock can block startup or shutdown because those requests lack the Selenium user agent.

    Thanks to [mzedeler](https://github.com/mzedeler) for the suggestion.

# 5.0.0

## Fixes that can fail a spec

* Underscores and hyphens now identify different HTTP headers (#474)

    A stub expecting `"X-Api-Key"` used to match a request that sent `"X-Api_Key"`. It now catches that typo. Stubbed responses can return both headers with separate values. Header names are still case-insensitive.

    * **In stubs and fixtures**, if you wrote `"content_type" => "application/json"` to set the standard header, change the key to `"Content-Type"`. The Ruby shorthand `content_type: "application/json"` still works in WebMock. A response stub that keeps the string key `"content_type"` now returns that literal header, so your client may stop parsing the response as JSON.
    * **In HTTP client code**, clients such as Excon and Typhoeus send `content_type:` with the underscore intact. To send JSON with the standard header, pass `"Content-Type" => "application/json"` to the client.
    * **With VCR**, old cassettes replay with default matching. Re-record an affected cassette if you match on request headers containing underscores or need an underscore restored in a recorded response. With `:new_episodes`, a mismatch can send a real request until you save the updated cassette.

    Thanks to [mikekelly](https://github.com/mikekelly) for the report.

* WebMock now records the body of multipart uploads made with Net::HTTP's `set_form` (#959)

    If your code calls `request.set_form(parts, 'multipart/form-data')`, stubs and callbacks can now inspect the encoded body and its matching `Content-Type` boundary. Previously the body was `nil`. To match a filename, use `with(body: /filename="report\.pdf"/)`.

    * **If you compare the whole body**, pass a fixed boundary, for example `request.set_form(parts, 'multipart/form-data', boundary: 'test-upload')`. Otherwise Net::HTTP generates a different boundary on each send.
    * **If VCR matches on request bodies or headers**, set that fixed boundary first, then re-record the affected cassettes. With a fresh boundary on every run, even a new recording misses and `:new_episodes` can repeat the real upload. VCR's default method and URI matching still works.

    A stubbed upload can now raise the same error as a real upload if the file is closed. Recorded file contents stay in memory until the request history is reset.

    Thanks to [speckins](https://github.com/speckins) for the report.

# 4.4.1

* Allow `diff-lcs` 2.x so upgrading WebMock no longer forces projects using it back to 1.x (#1155)

    Thanks to [JulienItard](https://github.com/JulienItard) for the patch.

# 4.4.0

* Show request body differences when `assert_requested` or an RSpec request expectation fails (#825)

    If your test expects `POST /orders` with `"total": 10` in the JSON body and the request omits that field, the failure message now shows `total: expected 10, but the field was missing`. Previously, you had to find the difference in the request history. WebMock shows a short diff when one distinct request matches the method and URL and its body explains the mismatch.

    For multiline XML and plain text, the diff shows line numbers, with `-` for expected lines and `+` for lines actually sent. This uses the `diff-lcs` gem. Unregistered request errors previously printed JSON differences as arrays such as `["+", "total", 10]`. They now use the same wording and skip stubs with a different method or URL. When several JSON fields differ, both messages show the expected and recorded bodies if that takes no more space than listing the changes.

    Thanks to [Adrian1707](https://github.com/Adrian1707) and [odinhb](https://github.com/odinhb) for the examples.

* Fix `IOError: ungetbyte failed` when matching large file uploads

    With Curb, Patron or em-http-request, even calling `file.eof?` before an upload could trigger the error and leave the file at the end. WebMock now matches and records the bytes from the current position and leaves the file ready for the HTTP client to read.

# 4.3.0

* Allow real requests except to destinations listed in `disallow:` (#1058)

    `WebMock.allow_net_connect!(disallow: ["billing.example.com"])` lets tests reach other hosts. When WebMock intercepts a request to the billing host, it raises `WebMock::NetConnectNotAllowedError` unless a stub matches. `disallow:` accepts the same matchers as `allow:`.

    Thanks to [sandfortw](https://github.com/sandfortw) for the suggestion

* Fix `RequestStub#then` silently ignoring its block (#1037)

    Previously, `stub.then { |s| s.with(query: {page: "1"}) }` ignored the block. The stub now requires `page=1`, so a request without it no longer matches. With a block, `then` returns the block's result. Without a block, it still chains responses as before.

* Fix Excon splitting stubbed chunks when `Transfer-Encoding` is `["gzip", "chunked"]`

    WebMock now keeps transfer encodings in the order you specify. With `body_chunks: ["ab", "cd"]` and Excon's `chunk_size: 1`, the streaming callback now receives `"ab"` and `"cd"`. Previously it received four single bytes.

# 4.2.0

* Add support for `body_chunks:` to specify which chunks a streaming HTTP client receives from a stub (#629)

    With `to_return(body: "hello")`, Net::HTTP yields `"hello"` to the `read_body` block in one call. With `to_return(body_chunks: ["hel", "lo"])`, it calls the block twice, first with `"hel"` and then with `"lo"`. This lets you test how your code handles a message split across two reads.

    Curb and Typhoeus also deliver the chunks to `on_body`, and Excon delivers them to `response_block`. Reading the whole body returns `"hello"` with any adapter.

# 4.1.0

* Match request headers with `hash_including` and `hash_excluding` (#942)

    `with(headers: hash_including("Authorization"))` now matches any request with an Authorization header. Use `hash_excluding("Authorization")` to match requests without that header. Both WebMock's and RSpec's matchers work here. Previously, using either matcher raised `NoMethodError`.

    Header names follow the same rules as in a plain header hash. Ordinary values such as strings and numbers compare as text. You can also match a value with a regexp, for example `hash_including("Authorization" => /^Bearer /)`, or with another matcher that implements `===`.

    For repeated headers, supply an array of strings. Combining a header matcher with `basic_auth` raises `ArgumentError`. To match basic authentication, include the expected Authorization header value in `hash_including`.

* Match raw multipart request bodies (#623)

    You can now match an uploaded filename with `with(body: /filename="report\.pdf"/)`, even when the file contains binary data. A regexp can match part of the raw multipart body. A string matches the entire body byte for byte. A lambda receives the raw body.

    WebMock still doesn't parse multipart form fields, so using a hash, an array, `hash_including` or `hash_excluding` as a multipart body pattern raises `ArgumentError`.

    Net::HTTP forms sent with `set_form` are recorded without a body, so any body pattern raises `ArgumentError` for those requests. Typhoeus and Curb pass WebMock the form fields, so patterns that expect the raw multipart body won't match.

# 4.0.0

4.0 requires Ruby 3.0 or later. Its other changes fix behaviour that was wrong in 3.x, so a spec fails only if it passed because of one of them. A typical test suite needs no changes: a stub such as `stub_request(:get, url).to_return(body: "ok")` works as before, a request that sends `{id: 1}.to_json` still matches `with(body: {id: 1})`, and VCR records and replays as before.

## Breaking change

* **Ruby 3.0 or later, and crack 0.4.6 or later.** On Ruby 2.6 and 2.7, Bundler keeps installing WebMock 3.x. On JRuby, 4.0 needs JRuby 9.4 or later. If your Gemfile pins crack below 0.4.6, loosen the pin.

## Fixes that can fail a spec

* **Stubs that didn't do what they said now fail where they are declared.** A bare `to_return` crashed on the first matching request, `to_raise(:timeout)` returned a 200 instead of raising, and `to_return(status: 404) { ... }` dropped the status. These now raise `ArgumentError`.

* **Request bodies that aren't valid JSON no longer match a hash pattern.** A request that sent `{a: 1}` as JSON matched `with(body: {a: 1})`, although a real server would reject it. JSON from `to_json` isn't affected. Before upgrading, run your specs on 3.42.0 and fix any JSON body warnings it prints.

* **Real Net::HTTP requests behave as without WebMock.** This only matters if your specs make real requests through Net::HTTP that aren't stubbed or recorded with VCR. The block given to `request` now gets the response while Net::HTTP reads it, instead of after WebMock has read all of it.

Statuses such as `:ok` still print the deprecation warning added in 3.39.0, rather than raising. Use a number, such as `200`.

## If a spec fails

### Stub declarations

* For an empty 200 response, leave off a bare `to_return`, or give it a response, such as `to_return(status: 200)`. `to_return` and `to_return_json` with no arguments, an empty list or empty `**options` raise `ArgumentError`, and so does a `nil` response, which raised `NoMethodError` before.
* Give `to_raise` an exception class, an exception or a message, such as `to_raise(StandardError)`. Use `to_timeout` for a timeout.
* Give `to_return` either responses or a block, such as `to_return { |request| {status: 404, body: "x"} }`.

The same checks apply to `and_return`, `and_return_json` and `and_raise`.

Thanks to [Daniel Pepper](https://github.com/dpep)

### JSON request bodies (#432)

3.41.0 started reading JSON request bodies with `JSON.parse`, and fell back to WebMock's old JSON parser with a deprecation warning. 4.0 drops the old parser, so a body declared as a hash, an array, `hash_including` or `hash_excluding` no longer matches:

* a request body that isn't valid JSON, such as `{a: 1}` or `{'a': 1}`. Send `{a: 1}.to_json` instead.
* a value the old parser read differently. The body `{"amount":1e+20}` matches `{amount: 1e20}`, not `{amount: "1e+20"}`.

A lambda or matcher in a body pattern now gets only the value `JSON.parse` returns, such as the Float `1.0e+20`. One that calls a String method on it, such as `start_with?`, raises `NoMethodError`, which fails the request even when another stub would match. 3.42.0 warns about such a lambda only when the old reading matched.

When the only reason a stub doesn't match is that the request body isn't valid JSON, the failure message now says so and quotes the parser's error, unless body diffs are hidden with `WebMock.hide_body_diff!`.

### Real Net::HTTP requests (#742)

Previously, with real requests allowed, WebMock read the whole response before calling the block given to `request`. So `response.read_body { |chunk| ... }` got the body in one piece, and `response.decode_content = true` in the block left a gzip body compressed. Now the block gets the response while Net::HTTP reads it, as without WebMock, unless an `after_request` callback for Net::HTTP, such as VCR's, needs the whole body first. A callback registered with `except: [:net_http]` doesn't.

Code that relied on WebMock reading the body first can now fail, as it does without WebMock:

* Another request on the same connection, sent inside the block or after breaking out of it before the body is read, can fail. Send it after the block returns, or on another connection.
* `read_body` with a block, called after a request made with a block has returned, raises `IOError`. Call it inside the block.
* When the connection drops while the body is read, the net-http versions in Ruby 3.4 and later raise instead of retrying. That includes `http.get` without a block of your own, since it passes one to `request`. The net-http versions in Ruby 3.3 and earlier retry a GET and run the block again, even when the block raised `IOError`.

# 3.42.0

* Fix VCR failing to replay responses recorded with the `auto_inflate` feature of the `http` gem (#1154)

    Previously, for a real request made with `HTTP.use(:auto_inflate)`, `after_request` callbacks got the inflated body together with the `Content-Encoding: gzip` header of the compressed one. VCR, hooked into WebMock, recorded both, and replaying the cassette raised `Zlib::DataError: incorrect header check`, because the feature tried to inflate the body again. With VCR's `decode_compressed_response` option, recording raised `Zlib::GzipFile::Error` instead.

    Callbacks now get the inflated body without the `Content-Encoding` header, as they do for a body that Net::HTTP inflates. A `Content-Length` header, when the response has one, gives the size of the inflated body. The response the client returns is unchanged, and so are the headers of a response with an empty body, such as one to a HEAD request.

    A cassette recorded this way replays the response with those headers, while the real response keeps the headers of the compressed body.

    This doesn't cover a client that inflates with a subclass of the feature, or responses returned by the `caching` feature of `http` 6. Callbacks get those as before.

    Cassettes recorded with older versions that have the `Content-Encoding` header on an inflated body still fail. Record them again, or remove that header from their responses. Their `Content-Length` is still that of the compressed body.

# 3.41.0

WebMock now parses JSON request bodies with Ruby's `JSON.parse`, instead of its old parser, which converted JSON to YAML and failed on or misread some valid JSON. Every body pattern that matched on 3.40.0 still matches. If one matches only as the old parser reads the body, WebMock prints a deprecation warning, because 4.0 drops the old parser and the pattern won't match there.

* Match JSON request bodies with an escaped backslash in a string (#432)

    Previously, a hash body pattern didn't match a JSON body with an escaped backslash inside a string, such as JSON inside JSON, because the old parser failed on it. For example, `with(body: {data: '{"url":"/p?a=1\u0026b=2"}'})` didn't match the body `{"data":"{\"url\":\"/p?a=1\\u0026b=2\"}"}`. It now matches.

    Strings that the old parser changed now match too, for example `"a\u000ab"`, which it read as `"a b"`.

* Match numbers with an exponent in JSON request bodies

    Previously, a number such as `1e2` or `1e+20` in a JSON body was read as a String, so `with(body: {amount: 1e20})` didn't match the body `{"amount":1e+20}`, which `to_json` generates for that hash with recent json versions, such as the one in Ruby 4.0. It now matches.

* Deprecate body patterns that match a JSON request body only as the old parser reads it

    The old parser read some bodies that aren't valid JSON, and some values differently from `JSON.parse`. For example, `with(body: {a: 1})` matches the body `{a: 1}`, and `with(body: {amount: "1e+20"})` matches the body `{"amount":1e+20}`, because the old parser read that number as a String. Such a pattern still matches, and WebMock prints a warning once for each pattern:

    ```
    WebMock deprecation warning: the body pattern {"a" => 1} matched the request body "{a: 1}" only as WebMock's old JSON parser reads it. WebMock 4.0 drops that parser, so it won't match. Send valid JSON, for example from to_json, and write the pattern for what JSON.parse returns.
    ```

    To fix it, send valid JSON, for example `{a: 1}.to_json`, and write the pattern for what `JSON.parse` returns, such as `{amount: 1e20}`.

* Don't raise Psych errors for JSON request bodies such as one with an unquoted date

    Previously, with Psych 4 or later (the default since Ruby 3.1), a JSON body such as `{"a": 2020-01-01}`, which isn't valid JSON, raised `Psych::DisallowedClass` when a stub had a hash body pattern, instead of WebMock's error for an unregistered request. It now doesn't match the pattern.

* Name a future major version in the deprecation warning for statuses such as `:ok`

    The deprecation warning for a status such as `:ok`, added in 3.39.0, said that WebMock 4.0 would raise `ArgumentError` for it. 4.0 changes how JSON request bodies are read and doesn't change statuses yet, so the warning now names a future major version.

# 3.40.0

* Add support for `Curl::Multi` (#535)

    Previously, WebMock didn't see requests sent with `Curl::Multi`. A handle added with `multi.add` and sent with `multi.perform` went to the real server, even when a stub matched it or real connections were disabled, and WebMock didn't record it.

    Now a handle that matches a stub gets the stubbed response during `multi.perform`, and one that is neither stubbed nor allowed raises `WebMock::NetConnectNotAllowedError` from `multi.add`. Allowed requests still run together in curb's own multi loop. WebMock records both, and `WebMock.after_request` callbacks get both.

    If your tests send `Curl::Multi` requests to real servers, stub them or allow their hosts, for example with `WebMock.disable_net_connect!(allow: "api.example.com")`. VCR, hooked into WebMock, now records and replays these requests too, and raises `VCR::Errors::UnhandledHTTPRequestError` for one that a cassette doesn't have, so record such cassettes again.

    Thanks to [Todd Fisher](https://github.com/taf2)

* Drop curb callbacks on `Curl::Easy#reset` for stubbed requests, as curb does

    Previously, a callback such as `on_complete`, set before `reset`, still ran for a stubbed request made after it. Curb drops every callback on `reset`, so a real request didn't run it. If your tests rely on such a callback, set it again after `reset`.

# 3.39.0

* Fix tracing libraries that wrap HTTPClient failing on stubbed requests (#1010)

    Previously, for a stubbed request, WebMock's version of HTTPClient's private `do_get_block` method returned a `Thread::Queue` instead of the response that HTTPClient's own version returns. Libraries that wrap the method to trace requests, such as Datadog's, read that result as the response.

    It now returns the response, as it already did for real requests.

* Match and record Net::HTTP URL encoded forms set with `set_form` (#959)

    Previously, WebMock saw no body for a request whose form was set with `request.set_form([["foo", "bar"]])`, because Net::HTTP encodes such a form only when it sends the request. A stub such as `with(body: {"foo" => "bar"})` didn't match, and callbacks and VCR recorded the request without its body.

    WebMock now records the body of a URL encoded form given as a hash or an array of pairs, as Net::HTTP encodes it, and leaves sending the request to Net::HTTP. A multipart form, or a form given as another enumerable, which may be read only once, is recorded without a body, as before. If VCR, hooked into WebMock, matches requests on their body, record cassettes that contain such requests again.

* Fix async-websocket connections failing with WebMock enabled (#953)

    Previously, connecting with `Async::WebSocket::Client` raised `NoMethodError: undefined method 'acquire' for nil`, even to a host that allowed real connections. async-websocket takes a connection from the async-http client's pool, and WebMock's version of the client had no pool.

    The client now hands out its real connection pool when WebMock's settings allow real connections to the host, and raises `WebMock::NetConnectNotAllowedError` otherwise. WebMock can't stub or record what a library sends over such a connection, and neither can VCR, so with VCR hooked into WebMock, allow the host with `WebMock.disable_net_connect!(allow: ...)`.

* Match the Cookie header that Typhoeus sends for the `cookie` option (#813)

    Previously, `Typhoeus.get(url, cookie: "key=value")` sent `Cookie: key=value`, but WebMock recorded the request without it, so a stub with `with(headers: {"Cookie" => "key=value"})` didn't match.

    WebMock now records the header, unless the request sets its own Cookie header, which is then the one sent, or uses libcurl's cookie engine with `cookiefile`, `cookiejar` or `cookielist`, which adds its own cookies to it. If VCR, hooked into WebMock, matches requests on their headers, record cassettes that contain such requests again. VCR now records the cookie too, so filter it, for example with `filter_sensitive_data`, if it is a secret.

* Fix VCR failing to replay Typhoeus requests when hooked into both Typhoeus and WebMock (#973)

    Previously, with `hook_into :typhoeus, :webmock`, VCR warned that "There appears to be a bug in WebMock's after_request hook", and replaying a Typhoeus request from a cassette raised `ArgumentError`. VCR's Typhoeus hook answered the request before WebMock saw it, and WebMock still passed the request to `after_request` callbacks, as `nil`.

    WebMock now leaves out requests it didn't see. On older versions, `hook_into :webmock` alone records and replays Typhoeus requests too.

* Run the instrumentation of the `http` gem 6 for stubbed requests (#881)

    Previously, with version 6 of the `http` gem (HTTP.rb), a stubbed request skipped the instrumentation feature, so `HTTP.use(instrumentation: {instrumenter: ...})` emitted no `request.http` events for it. In every version, a stubbed timeout or `HTTP::Error` emitted no `error.http` event.

    Stubbed requests now emit the same instrumentation events as real ones. Other features that HTTP.rb 6 runs around a request, such as caching and digest auth, still don't run for stubbed requests.

* Fix Net::HTTP uploads raising `ArgumentError` for body streams whose `read` needs a length (#644)

    Previously, a request with `body_stream` set to an object with `def read(length, buffer = nil)` raised `ArgumentError: wrong number of arguments`, even with real connections allowed, because WebMock called `read` without arguments. Net::HTTP itself always passes a length, so the upload worked without WebMock.

    WebMock now reads such a stream in chunks.

* Fix failure messages raising `Encoding::CompatibilityError` for bodies in different encodings (#668)

    Previously, the message for an unstubbed request, or for a failed `assert_requested`, could raise `Encoding::CompatibilityError: incompatible character encodings: BINARY (ASCII-8BIT) and UTF-8` instead of showing the failure. This happened when the message listed a UTF-8 body with non ASCII characters, such as a stub `with(body: "café")`, next to a binary one, such as an uploaded image.

    Such messages now show the failure, with bytes that aren't valid UTF-8 written as escapes, such as `\xFF`.

* Show URI templates, regexps and query options as Ruby in the list of registered stubs (#938)

    Previously, the registered stubs listed for an unstubbed request put every URI in quotes, so a template stub was shown as `stub_request(:get, ""http://localhost:9200/{index}/_search"")`, a regexp as a string, and a query given to `with` was written inside the quotes.

    The list now shows `stub_request(:get, Addressable::Template.new("http://localhost:9200/{index}/_search"))`, a regexp as a regexp, and a query that isn't part of the URL as `with(query: ...)`. The suggested stub for the unmatched request is unchanged.

* Leave out of the body diff the values that a regexp in a stub's body pattern matches (#840)

    Previously, when a request didn't match a stub such as `with(body: {"email" => /@/}, headers: {"X-Token" => "1"})` because of its headers, the body diff in the message still listed `["~", "email", "milo@carter.net", /@/]`, so the regexp looked like the cause.

    The diff now leaves out the values that such a regexp matches.

* Leave the User-Agent header out of the suggested stub for an unmatched request (#596)

    Previously, the stub that WebMock suggests, as in "You can stub this request with the following snippet", required the request's `User-Agent`, such as `'User-Agent'=>'Ruby'` or one with the client's version. A stub pasted from it stopped matching when the client was upgraded or the tests ran on another platform.

    The suggestion now leaves `User-Agent` out, so it matches whatever the client sends. The message still shows the request with all its headers.

* Fix loading a YAML or Marshal dump of an em-http-request client while WebMock is enabled (#729)

    Previously, `YAML.unsafe_load(client.to_yaml)` or `Marshal.load(Marshal.dump(client))` raised `ArgumentError: undefined class/module EventMachine::HttpClient::CookieJar`, because WebMock replaces `EventMachine::HttpClient` with a subclass.

    Such a dump now loads. A dump made while WebMock is enabled names WebMock's subclass, so load it where WebMock is loaded.

* Convert a status given as a string of digits, and deprecate statuses such as `:ok` (#802)

    Previously, `to_return(status: "201")` gave the code `"2"` in Net::HTTP, because WebMock kept the string and adapters used its first character as the code. `to_return(status: :ok)` gave the code `"o"`, or `0` in some clients, without an error.

    A string of digits is now converted to a number. A status such as `:ok`, `"ok"` or `200.0` now prints a deprecation warning, and WebMock 4.0 will raise `ArgumentError` for it. Use a number such as `200`, or `Rack::Utils.status_code(:ok)` in a Rack app. A code and reason pair such as `[200, "OK"]` works as before.

* Keep each cookie of a stubbed response with several `Set-Cookie` headers, in order (#470)

    Previously, a raw response such as `to_return(File.read("response.txt"))` with two `Set-Cookie` lines gave clients one comma joined `Set-Cookie` value, which can't be split back, since a cookie such as `a=1; Expires=Wed, 21 Oct 2026 07:28:00 GMT` contains a comma. A stub such as `to_return(headers: {"Set-Cookie" => ["sid=old; Max-Age=0", "sid=new"]})` gave the cookies sorted, so a client applied `sid=old; Max-Age=0` last and deleted the cookie, and Curb got them on one header line.

    Each client now gets the cookies as it would from a server sending these lines: separately, in the given order, on lines of their own in Curb, and joined in `headers["Set-Cookie"]` and listed in `response[:cookies]` in Excon. Other repeated response headers are unchanged.

    A test that expected the cookies of such a stub joined, or sorted, now gets them as a real server would send them. For a real response with several cookies, `after_request` callbacks, and so VCR, now get them in the order the server sent them instead of sorted, and for Excon each cookie instead of the joined header, so recordings and snapshots of them can change.

* Point out when a request URL and a stub's URL differ in a slash at the end of the path (#864)

    WebMock treats `http://example.com/users` and `http://example.com/users/` as different URLs, since servers can too. Previously, when a request missed a stub because of that slash, the message didn't say why.

    The registered stubs listed for an unstubbed request, and the message of a failed `assert_requested` or `have_been_made`, now point out the slash. Matching is unchanged.

# 3.38.0

* Allow or disable real requests only within a block (#1110)

    `WebMock.allow_net_connect!` and `WebMock.disable_net_connect!` now take a block, for example `WebMock.disable_net_connect!(allow: "api.example.com") { ... }`. The settings apply only while the block runs. When it ends, even with an exception, the settings from before the call come back.

    Previously, either method ignored a block. In `WebMock.allow_net_connect! { Net::HTTP.get(uri) }`, the request never ran, and real requests stayed allowed until the settings changed again. Code in such a block now runs.

    The settings are global, so other threads see them while the block runs. Don't run such blocks in several threads at once, because they can restore each other's settings in the wrong order.

    Thanks to [Yegor Bugayenko](https://github.com/yegor256) for the suggestion

* Record the form Content-Type of Typhoeus requests with a hash body (#463)

    Previously, `Typhoeus.post(url, body: {page: 2})` sent `Content-Type: application/x-www-form-urlencoded`, but WebMock recorded the request without it. A stub with `with(body: {page: 2})` didn't match, and neither did a stub that required that header.

    WebMock now records the header whenever Typhoeus sends it for a hash body: for a POST, even with an empty hash, and for any other method except PUT and HEAD, unless the form is empty.

    A request that sets its own Content-Type keeps it. Multipart forms, such as a hash with a file or a request with `multipart: true`, still have no Content-Type recorded, except an empty POST, which Typhoeus sends URL encoded even then. Requests with `nobody: true` have none either.

    Callbacks, `WebMock.executed_requests` and VCR see the header too, and the stub suggested for an unmatched request includes it and shows a form body as a hash. Update assertions that compare all the headers of such a request. If VCR, hooked into WebMock, matches requests on their headers, record the affected cassettes again.

* Keep a `with` block when `with` is called again with options only

    Previously, `stub_request(:post, url).with { |request| request.body == "yes" }.with(headers: {"X-A" => "1"})` dropped the block, so the stub also matched a request with that header and the body `"no"`. A later `with` call already kept the options it didn't give, such as `body:`, and now keeps the block too. The same applies to `a_request`.

    A stub or request expectation that matched only because the block was dropped no longer matches. Calling `with` again with a block, or with an option given before, still replaces it.

* Match numbers and boolean values in query patterns (#371)

    Previously, `with(query: hash_including(page: 2))` never matched `?page=2`, because query values in a request are strings and WebMock compared them with the Integer `2`. A plain hash had the same problem when the stub's URI was a regexp, a template or a lambda, as in `stub_request(:get, /example/).with(query: {page: 2})`. With a string URI, an array of numbers such as `{tag: [2, 10]}` didn't match `?tag[]=2&tag[]=10`.

    WebMock now compares numbers, `true` and `false` in query patterns as strings, including inside nested `hash_including` and `hash_excluding` matchers.

    This also makes `hash_excluding` work with such values. Previously, `with(query: hash_excluding(page: 2))` matched `?page=2`. A test that passed only because of this will now fail.

* Fix nested `hash_including` and `hash_excluding` with symbol keys in RSpec (#900)

    Previously, in RSpec, `with(body: {user: hash_including(role: "admin")})` never matched the JSON body `{"user":{"role":"admin"}}`. WebMock converted the keys of the outer hash to strings, but not those of a matcher inside it, and the parsed body has string keys. For the same reason, a nested `hash_excluding` with symbol keys never excluded anything, so `with(body: {user: hash_excluding(role: "admin")})` matched that body too.

    The same applied to query patterns: `with(query: hash_including(filter: hash_excluding(role: "admin")))` matched `?filter[role]=admin`.

    Nested matchers now get string keys too, as do hashes inside RSpec's `array_including` and `array_excluding`. A test that passed only because a nested `hash_excluding` excluded nothing will now fail.

* Fix `hash_including` and `hash_excluding` nested in a query hash

    Previously, `stub_request(:get, "www.example.com").with(query: {filter: hash_including("role" => "admin")})` never matched `?filter[role]=admin&filter[active]=true`, because WebMock wrote the matcher into the stub's URL as text. With a regexp, a template or a lambda URI, such a stub never matched in RSpec, where `hash_including` and `hash_excluding` are RSpec's own matchers.

    Such stubs now match with every kind of URI.

* Ignore letter case in allowed host names (#819)

    Previously, `WebMock.disable_net_connect!(allow: "Anachronic.local")` blocked requests to that host, because WebMock compared the allowed name with the request's host, which it writes in lowercase. The same applied to a host with a port, such as `"Anachronic.local:8080"`, and to host names given as `net_http_connect_on_start`.

    Such requests are now allowed and reach the real server. Host names are not case sensitive, and allowed URLs have ignored the letter case of the host since 3.30.0.

* Fix URI templates not matching encoded characters in query values (#468)

    Previously, `stub_request(:get, Addressable::Template.new("https://example.com/test{?q}"))` didn't match `https://example.com/test?q=env%3Aproduction`, although the template itself matches that URL. The same happened with `?q=env:production`, and with other punctuation such as `/`, `@` or `=`, encoded or not.

    Both now match. As with string URIs, a stub can't tell such an encoded character from the character itself.

* Fix stubs with a hash body pattern raising on binary request bodies (#333)

    Previously, a stub such as `stub_request(:post, url).with(body: {"name" => "x"})` raised `ArgumentError: invalid byte sequence in UTF-8` when the request body was binary data, such as an uploaded image. Since WebMock checks the newest stub first, this also broke requests that an older stub would have answered.

    Such a body now doesn't match the hash pattern, so WebMock moves on to the next stub, as it already did for a body that isn't valid JSON.

* Fix unstubbed requests with some form bodies raising `ArgumentError` instead of WebMock's error

    Previously, when a request with a URL encoded body matched no stub, WebMock could raise `ArgumentError` while it built the suggested stub for its error message. This happened when the body was binary data, or when it repeated a key, as in `a=1&a=2`, with `query_values_notation` set to `:flat`.

    WebMock now raises its usual error, and the suggested stub shows such a body as a string.

* Fix Net::HTTP `OPTIONS *` requests raising `Addressable::URI::InvalidURIError` (#982)

    Previously, `http.request(Net::HTTP::Options.new("*"))` raised `Invalid port number`, even with real connections allowed, because WebMock could not build a URI from the `*` request target.

    WebMock now records such a request with the path `/*`, so stub it as `stub_request(:options, "www.example.com/*")`. Real requests still send `OPTIONS *`. Stubs and `assert_requested` can't tell such a request from an `OPTIONS` request for the path `/*`.

* Apply a changed `query_values_notation` to URLs that WebMock has already seen

    Previously, after `WebMock::Config.instance.query_values_notation = :flat_array`, a URL that WebMock had already seen kept the query it got with the earlier notation, so `?a=1&a=2` still became `?a=2`. Whether a stub matched depended on which tests ran first.

    WebMock now reads each request's URL with the current notation. A stub keeps the query as WebMock read it when the stub was declared, so set the notation before declaring stubs.

* Match `with(query: "...")` pairs in any order with `:flat_array`

    Previously, with `WebMock::Config.instance.query_values_notation = :flat_array`, `with(query: "b=2&a=1")` didn't match a request for `?b=2&a=1`, and `with(query: "a=2&a=1")` didn't match `?a=2&a=1`. Only patterns with their pairs in sorted order matched.

    Such patterns now match their pairs in any order, as a query in the stub's URL already did. A stub can't tell `?a=1&a=2` from `?a=2&a=1`.

* Fix URLs that repeat a query key without a value raising with `:flat_array`

    Previously, with `:flat_array`, any request for a URL such as `?a&a=2` raised `ArgumentError`. It now matches `with(query: "a&a=2")`, but not `with(query: "a=&a=2")`, since the key has no value rather than an empty one.

# 3.37.0

* Add `executed_requests` to inspect the requests made (#1069)

    `WebMock.executed_requests` returns every request made since the last reset, in order, including repeated ones. You can assert on each one's body or headers, for example `JSON.parse(WebMock.executed_requests.last.body)`.

    Previously, this needed WebMock internals such as `WebMock::RequestRegistry.instance.requested_signatures.hash.keys`, which list each distinct request only once.

    Thanks to [John Gallagher](https://github.com/johngallagher) for the idea, which we started pairing on at EuRuKo 2024 in Sarajevo.

* Fix stub matching for consecutive Curb PUT requests on the same handle

    After `curl.http_put("first")`, WebMock could match a subsequent `curl.http_put` against the previous body. It now matches the second request with an empty body.

* Run HTTPClient request filters once per attempt on real requests

    Previously, WebMock could run a filter twice, so a filter that generated a request ID could send a different ID to the server than the one WebMock recorded.

* Fix async HTTPClient requests hanging when an `after_request` callback is registered

    Previously, with real connections allowed, WebMock read the response body for the callback from the same stream as your code, so reading part of a `get_async` response before calling `join` could hang.

* Match file and stream uploads by their content

    Previously, a body pattern such as `with(body: "abc")` never matched a Curb, Patron or em-http-request request that uploaded a file or stream, because WebMock compared the pattern with the file object. Stubs now compare it with the uploaded bytes for Curb and Patron, and `assert_requested` does so for all three.

    Blocks given to `stub_request(...).with` still receive the original file or stream.

* Count em-http-request requests blocked by `disable_net_connect!`

    Previously, WebMock did not record them, so `assert_requested` did not count them. They are now counted, as with other HTTP clients.

# 3.36.0

* Fix matching of indexed arrays nested inside arrays of hashes (#1144)

    Previously, WebMock read indexed arrays nested inside an array of hashes, such as `a[][b][0][c]=1`, as hashes with `"0"`, `"1"` keys. WebMock writes that form itself, so `with(query: {"a" => [{"b" => [{"c" => "1"}]}]})` with a regexp URI did not match `?a[][b][][c]=1`, and a Typhoeus request with that hash as its body did not match a stub with the same hash.

    If a stub uses the old shape, such as `{"a" => [{"b" => {"0" => {"c" => "1"}}}]}`, for example one copied from WebMock's suggested stub, use arrays instead.

    Thanks to [Hamza Tarar](https://github.com/ihamzatarar)

* Fix matching of arrays of hashes that repeat a nested key

    Previously, WebMock put a nested key repeated under `[]` into the first hash of the array, so `items[][address][city]=X&items[][address][city]=Y` was read as one item with the city `Y`. A stub listing both items did not match, and a stub for `X` and `Y` also matched a request for `Z` and `Y`. Rails and Faraday encode arrays of nested hashes this way.

    Such keys now go into a new hash, as in Rack. If a stub lists such an array as one item, for example one copied from WebMock's suggested stub, list every item.

    Queries that mix a value and nested keys under the same name, such as `a[][b]=1&a[][b][c]=2` or `a[c]=1&a[c][]=2`, no longer raise `IndexError` or join the values into one string.

* Apply Net::HTTP `response_body_encoding` to stubbed response bodies (#1138)

    Previously, stubbed Net::HTTP responses ignored `Net::HTTP#response_body_encoding=` and `Net::HTTPResponse#body_encoding=`. A body stubbed as binary, for example from a raw response file, stayed `ASCII-8BIT` even with `http.response_body_encoding = true` and a `Content-Type` of `text/plain; charset=utf-8`.

    Stubbed bodies now get the encoding real responses get: with `true`, the charset from the `Content-Type` header or an HTML `<meta>` tag, and otherwise the encoding the setting names. Without the setting, a body keeps the encoding it was stubbed with.

    Thanks to [Yang Bai](https://github.com/ybai08)

* Give each stubbed Net::HTTP response its own copy of the body

    Previously, a stubbed Net::HTTP response returned the stubbed body string itself. A body stubbed with a frozen string, such as a literal in a file with `# frozen_string_literal: true`, made `response.body.force_encoding("UTF-8")` raise `FrozenError`, which a real response never does. Changing the body in place, for example with `response.body << "!"`, changed it for later requests to the same stub too.

* Keep the size of async-http responses to HEAD requests (#1143)

    async-http gives the size of a response to a HEAD request as `response.body.length`, not as a header. Previously, a response stubbed with `stub_request(:head, url).to_return(headers: {"Content-Length" => "42"})` ignored the `Content-Length`: its body was `nil` over HTTP/1 and had a length of 0 over HTTP/2. A real response lost its size, with a `nil` body, when a `WebMock.after_request` callback was registered, for example while VCR was recording, and the recorded response had no `Content-Length`.

    A stubbed response now takes its size from the stubbed `Content-Length`, or from the stubbed body without one, as before. A real response keeps its size when a callback is registered, and the recorded response has it as its `Content-Length`.

    Thanks to [Andrew K. Fader](https://github.com/andrewfader)

* Keep the URI query of HTTPClient requests that pass a query argument (#1145)

    Previously, WebMock dropped the query in the URI when an HTTPClient request also passed the query argument. `HTTPClient.new.get("http://example.com/?a=1", {"b" => "2"})` requests `/?a=1&b=2`, but WebMock saw `/?b=2`, and with `{}` as the query argument it saw no query at all. A stub or `a_request` expectation could match a URL that was never requested.

    If a stub or expectation for such a request leaves out the query in the URI, add it, for example `stub_request(:get, "http://example.com/?a=1&b=2")`. Record VCR cassettes with such requests again.

    Thanks to [AmeenKhan12345](https://github.com/AmeenKhan12345)

# 3.35.0

* Fix `get_file` with Patron 1.1 (#1147)

    Previously, with Patron 1.1, `get_file` ignored stubs: it made a real request and wrote the real response to the file, even when real connections were disabled.

    With Patron 1.1, a stubbed `get_file` returns a response with a `nil` body, as Patron does. Read the body from the file.

    Thanks to [Bob Aman](https://github.com/sporkmonger)

* Stub and block streamed requests with Patron 1.1 (#1147)

    Previously, WebMock did not see requests made with `Session#stream` or the `get_stream`, `post_stream`, `put_stream` and `patch_stream` methods added in Patron 1.1, so they always reached the network.

    A stubbed streamed request yields a stream that reads the stubbed body, and returns a `Patron::TransferStats`. After-request callbacks run before the block, so they also run when the block exits early. For a real streamed request, callbacks receive the status and headers without the body.

    Thanks to [Bob Aman](https://github.com/sporkmonger)

* Fix Patron digest authentication when real requests are allowed

    Previously, when a Patron session had a username and password and a request reached the network, WebMock added an `Authorization: Basic ...` header to it. A session with `auth_type: :digest` sent the password in that header instead of waiting for the server's digest challenge.

* Fix a deprecation warning with Patron 1.0 and later (#1142)

    Previously, the first stubbed request printed `Patron::Response.new with positional arguments is deprecated`.

    Thanks to [Julik Tarkhanov](https://github.com/julik)

* Fix `require "webmock"` failing next to other libraries that define `HTTP::VERSION` (#1139)

    Previously, WebMock loaded its adapter for the `http` gem whenever a top-level `HTTP` with a `VERSION` was defined. Other libraries define one too, such as the gem published on RubyGems as `http.rb` (a different gem from `http`, which is also called http.rb). With such a library installed, `require "webmock"` raised `NameError: undefined method 'perform' for class 'HTTP::Client'`.

    Thanks to [thoran](https://github.com/thoran)

* Fix matching of indexed params with more than ten entries (#1141)

    Previously, WebMock ordered indexed params such as `a[0]` to `a[10]` as text, so `a[10]` came right after `a[1]`. A stub with the values in index order, such as `with(body: {"a" => [...]})`, did not match a form body with more than ten indexed values, or a query with more than ten indexed hashes.

    If a stub lists such values in the old order, for example one copied from WebMock's suggested stub, put them in index order.

    Thanks to [Andrii Furmanets](https://github.com/afurm)

# 3.34.0

* Allow `with(query: :any)` to match any query string (#1099)

    `stub_request(:get, "www.example.com").with(query: :any)` matches requests with any query string, or none. RSpec's `anything` works the same way. Previously, this raised `NoMethodError`, and you had to write `with(query: hash_including({}))`.

    Use a URL without query parameters when passing `query: :any`. Otherwise, WebMock raises `ArgumentError`.

    Thanks to [nightpool](https://github.com/nightpool)

* Raise a clear `ArgumentError` for an unsupported `query` option

    Previously, a value such as `with(query: :all)` raised `NoMethodError` (undefined method `split`). The new error lists the supported values.

* Show `anything` for keys given without a value to `hash_including` or `hash_excluding` outside RSpec

    Previously, with Minitest or Test::Unit, messages showed `#<WebMock::Matchers::AnyArgMatcher:0x...>`, for example for `with(query: hash_including(:a))`. RSpec's own matchers already showed `anything`.

* Provide `HTTP_HOST` to `to_rack` apps when the client has not supplied a Host header (#1084)

    Previously, requests from some HTTP clients reached the Rack app without `HTTP_HOST`. This caused host checks such as Sinatra's `HostAuthorization` to see an empty host.

    WebMock now fills in the host from the request URL, including the port when it is not the default. An explicit Host header is preserved.

    Thanks to [Benoit Tigeot](https://github.com/benoittgt)

* Fix Rack compatibility for `to_rack` apps

    The request environment now passes `Rack::Lint`.

    `SERVER_PORT` and `CONTENT_LENGTH` are now strings. If your app or tests read them directly, use string comparisons, such as `env['SERVER_PORT'] == "80"`. The environment also includes `SERVER_PROTOCOL`.

    `CONTENT_TYPE` is omitted when the request has no content type. The `Content-Length` header is passed only as `CONTENT_LENGTH`, without an extra `HTTP_CONTENT_LENGTH` entry. `Transfer-Encoding` is removed because the body has already been decoded.

    Repeated header values are joined into one string. Header values and the body read from `rack.input` now use binary (`ASCII-8BIT`) strings.

# 3.33.0

* Return `effective_url` as a String for stubbed Typhoeus responses (#869)

    Previously, this was an `Addressable::URI`. If your code calls methods such as `effective_url.host`, parse the returned string into a URI first.

    The URL keeps the request's port, query order and encoding. It follows curl's formatting: for example, `http://example.com:80` becomes `http://example.com:80/`. Stubbed timeouts now provide an `effective_url` too.

    Thanks to [Tom Brammar](https://github.com/tbrammar)

* Fix incorrect removal of default ports from displayed URLs

    WebMock could accidentally remove `:80` or `:443` from a URL's path or query. For example, an error message could show `/foo/bar` instead of `/foo:80/bar`.

    Only the host's default port is now removed. This also works when the port is immediately followed by a query string, as in `http://example.com:80?a=b`.

* Set `return_code` to `:ok` for completed stubbed Typhoeus requests (#736)

    `return_code` is now `:ok` and `return_message` is now `"No error"`; both were previously `nil`. This includes HTTP error responses such as 404: `:ok` means the transfer completed. Stubbed timeouts still return `:operation_timedout`.

    Thanks to [Michael Spiz](https://github.com/spizm)

* Fix the raw headers returned by stubbed Typhoeus responses

    The `response_headers` string now uses the stubbed HTTP status. For example, a 404 stub no longer reports `HTTP/1.1 200 OK`.

    Stubs without headers now return an empty `headers` hash (`{}`) instead of `nil`. Their `response_headers` contains the status line instead of being `nil`.

    The raw headers use binary string encoding, matching real responses. For timeouts, `response_headers` is now an empty string.

# 3.32.0

* Make a `Net::HTTP` object created while WebMock was enabled behave like any other `Net::HTTP` object after `WebMock.disable!` (#1067)

    Such an object, like a connection cached by net-http-persistent or by Capybara with Selenium, used to raise `ArgumentError` on `start` or a stubbed request, and `WebMock::NetConnectNotAllowedError` on any other request, after WebMock was disabled. It now sends real requests until WebMock is enabled again.

    Thanks to [Mike Taylor](https://github.com/sealabcore) and [James Rodovich](https://github.com/rodovich)

* Connect again when a request is retried on a `Net::HTTP` object that WebMock started without connecting and whose first real connection failed

    Such a retry used to raise `NoMethodError` (undefined method `closed?` for nil). It now tries to connect again, and raises the connection error if that fails too.

* Drop the `Transfer-Encoding` header from stubbed async-http responses, as WebMock already does with `Content-Length` (#1044)

    A stub with a `Transfer-Encoding` header, such as `chunked`, used to fail with "Message contains both transfer encoding and content length". async-http sets both headers itself from the body, and its responses from real servers don't include them either.

    Thanks to [Tim Mertens](https://github.com/tmertens)

* Record requests made with curb's `http_patch` as PATCH requests with their body (#1112)

    curb has `http_patch` since 1.0.8. WebMock recorded such a request as a GET, or as a POST after `post_body=`, so a PATCH stub never matched it.

    Thanks to [Andy Williams](https://github.com/sobakasu)

* Record a curb request sent without a body as having none, even after an earlier `http_post` or `http_patch` call with a body on the same `Curl::Easy` object

    For example, after `c.http_post("a=1")`, `c.reset` and `c.http(:POST)`, the second request was recorded with the body `a=1`, so a stub for that body matched it.

# 3.31.0

* Return the contents of a `File` or `Pathname` body given to `to_return_json`, or returned by its body lambda, instead of encoding the object as a JSON string (#1119)

    The file is read and closed as it is for `to_return`: when the stub is declared, or on each request when it comes from a lambda.

    Thanks to [Alex](https://github.com/ac1982)

* Match HTTP methods given as a string or in upper case, as in `stub_request("get", ...)`, `a_request("GET", ...)` or `assert_requested("post", ...)` (#821)

    Before, such a method never matched, so the stub never applied and negative expectations like `assert_not_requested("get", ...)` always passed. A test that passed only because of this can now fail.

    The method of a request is now always a lower case Symbol too. A request made with an upper case method, as Typhoeus does with `method: :POST`, now matches a `:post` stub, and callbacks and `with` blocks see `:post`.

    Thanks to [Euisan Kim](https://github.com/euisan)

# 3.30.0

* Allow narrowing an RSpec expectation on a stub with `with`, as in `expect(stub).to have_been_requested.once.with(body: "abc")` (#1128)

    The expectation counts only the requests that match both the stub and the conditions given to `with`. The stub itself does not change.

    Thanks to [Sébastien S.](https://github.com/inkstak)

* Show the JSON body hint for expectations narrowed with `with` too, and no longer show it when a block is given to the stub or expectation, since checking would mean calling the block

* Allow a full URL with a path in `disable_net_connect!(allow: ...)`, as in `allow: "https://github.com/mozilla/geckodriver/releases/latest"` (#977)

    URLs are compared the same way as in stubs, so the default port, letter case in the host, and the order and encoding of query parameters don't matter. A URL without a path or query allows every path on that scheme, host and port; a trailing slash restricts requests to `/` with no query string. Credentials in either URL are ignored.

    Thanks to [Henry Blyth](https://github.com/henrahmagix)

# 3.29.0

* Show a body diff for JSON requests whose content type has a `+json` suffix, such as `application/vnd.api+json`, and for the other content types WebMock already matches as JSON (#734)

    Thanks to [Olivier Brisse](https://github.com/ouranos)

* Ignore the case of JSON, XML and url-encoded content types when matching request bodies, and match bodies of any `+json` or `+xml` media type, such as `image/svg+xml`, as JSON or XML

* Suggest declaring a JSON body as a hash when a request fails to match only because the JSON is formatted differently (#649)

    A body declared as a string must match the request body exactly, including key order and whitespace. When that is the only difference, the error for an unregistered request and the failure message of a request expectation now say so, and suggest `with(body: JSON.parse(json_string))`. Matching JSON strings regardless of key order by default is planned for the next major version (#485).

# 3.28.0

* Fix `to_rack` apps receiving a `rack.session` they did not set up (#985)

    WebMock used to add a session hash to the Rack env, shared by every request to the same stub. This confused apps that check whether a session is present, such as Rails API-only apps, and carried session data over between requests. WebMock now leaves `rack.session` and `rack.session.options` unset, as a real server does. If your app needs a session, include session middleware in the app you pass to `to_rack`. `RackResponse#session` and `RackResponse#session_options` have been removed.

    Thanks to [Jan Graichen](https://github.com/jgraichen)

* Fix crash when matching a hash body pattern against a JSON or XML request that has no body

    Thanks to [Chris](https://github.com/ChrisJr404)

* No longer warn about curb versions newer than the last one tested

* Document regexp values in `hash_including`

    Thanks to [Christian Bruckmayer](https://github.com/ChrisBr)

* Remove unused `RequestSignatureSnippet#request_params`

    Thanks to [Daniel Pepper](https://github.com/dpep)

# 3.27.0

* Fix crash in async-http adapter when a request header has a nil value

    Thanks to [hikmetba-bit](https://github.com/hikmetba-bit)

* The async-http adapter now matches stubs against raw request header values instead of values parsed by protocol-http, consistent with the other adapters

* Add RSpec `hash_excluding` support to body matching

    Thanks to [Chris Gunther](https://github.com/cgunther)

* Fix `hash_excluding` ignoring keys given without a value and regexp values, in both query and body matching

* Fix crash when matching a request that has more than one `Content-Type` header

# 3.26.4

* Fix race condition in `HTTPClient` adapter async requests by @koic in #1131

# 3.26.3

* Confirm to work with curb 1.3.7

    Thanks to [Josch Bockler](https://github.com/jbockler)

* Fix NameError in async-http adapter on protocol-http1 >= 0.40

    Thanks to [Leslie Hoare](https://github.com/lesleh)

# 3.26.2

* Add support to parse http/2 request on curb adapter

    Thanks to [Christoph Rieß](https://github.com/criess)

* CurbAdapter alias `code` from `response_code`

    Thanks to [Christoph Rieß](https://github.com/criess)

* Add HTTP.rb v6.0.0 compatibility to http_rb adapter

    Thanks to [Erik Berlin](https://github.com/sferik)

# 3.26.1

* Fix compatibility with recent async-http versions

    Thanks to [Mikhail Doronin](https://github.com/misdoro)

# 3.26.0

* Support Addressable::URI in request patterns

    Thanks to [Alexey Zapparov](https://github.com/ixti)

# 3.25.2

* Return support for `em_http_request`

    Thanks to [Oleg](https://github.com/Koilanetroc)

# 3.25.1

* Fix FrozenError in Typhoeus streaming response body

    Thanks to [Patrick Jaberg](https://github.com/patrickjaberg)

# 3.25.0

* Resolve net-http adapter deprecation Ruby 3.4

    Thanks to [Earlopain](https://github.com/Earlopain)

# 3.24.0

* Ignore parsing errors when parsing invalid JSON or XML body to match against body pattern #1066

    Thanks to [Christian Schmidt](https://github.com/c960657)

* Added support for mocked HTTP::Connection#finished_request? method #1065

    Thanks to [Christian Schmidt](https://github.com/c960657)

* Detect if Patron is loaded by checking if Patron::Session constant is defined #1068

    Thanks to [Rodrigo Argumedo](https://github.com/rodrigoargumedo)

* Raising an ArgumentError when uri is passed as a Pathname object to stub_request or request expectation declaration.

* Dropped support for em-http-request on Ruby 3.4. The current version of em-http-request (1.1.7) is incompatible with Ruby 3.4 due to an unresolved issue (https://github.com/igrigorik/em-http-request/issues/365). Support for em-http-request will be re-enabled once the compatibility issue is resolved.

    Thanks to [Christian Schmidt](https://github.com/c960657)

# 3.23.1

* Added support for async-http version >= 0.65.0 [PR](https://github.com/bblimke/webmock/pull/1056)

    Thanks to [Jacob Frautschi](https://github.com/jakeonfire)

# 3.23.0

 * Fixed HTTP.rb adapter to support streaming real responses when WebMock is enabled.

    Thanks to [Viacheslav Nepomniashchikh](https://github.com/aka-nez) for reporting and investigating this [issue](https://github.com/bblimke/webmock/issues/1017).

# 3.22.0

  * Addressed an issue in the HTTPClient adapter where memoized stubbed responses and memoized request_signatures were incorrectly persisted between subsequent requests ([#1019](https://github.com/bblimke/webmock/issues/1019)). The implementation of a more robust thread-safety solution by [Tom Beauvais](https://github.com/tbeauvais) in [PR #300](https://github.com/bblimke/webmock/pull/300) not only resolved the memoization problem but also enhanced the overall thread safety of the adapter. This update ensures that stubbed responses and request signatures are correctly isolated to individual requests, improving both consistency and thread safety.

# 3.21.2

  * Corrected type checking in `WebMock::Response#assert_valid_body!` to accurately recognize `Hash` objects. Additionally, improved the clarity of the error message for unsupported body types, guiding users towards proper usage.

    Thanks to [Jake Robb](https://github.com/jakerobb) for reporting.

# 3.21.1

  * The stubbed Net::HTTPResponse#uri now returns request.uri, aligning it with the behavior of an actual Net::HTTPResponse.

    Thanks to [Abe Voelker](https://github.com/abevoelker) for reporting and to [Victor Maslov](https://github.com/Nakilon) and [Gio Lodi](https://github.com/mokagio) for the suggested solution.

# 3.21.0

  * Don't use deprecated Rack::VERSION for Rack >= 3

    Thanks to [Étienne Barrié](https://github.com/etiennebarrie)

  * Updated HTTPClient adapter, to build request signature using the URI after filters have been applied.

    Thanks to [Matt Brown](https://github.com/mattbnz)

# 3.20.0

  * Optimised EmHttpRequestAdapter performance.

    Thanks to [Ricardo Trindade](https://github.com/RicardoTrindade)

  * Removed runtime dependency on base64.

    Thanks to [Earlopain](https://github.com/Earlopain)

  * Typhoeus::Response objects constructed from stubbed responses now have all timing attributes set to 0.0.

    Thanks to [James Brown](https://github.com/Roguelazer)

  * Optimised WebMock::Util::Headers by removing redundant freeze invocations.

    Thanks to [Kazuhiro NISHIYAMA](https://github.com/znz)

  * The default stubbed response body, which is an empty String, is unfrozen.

  * When building signatures of requests made by http.rb, the request body encoding is now preserved.

# 3.19.1

  * When passing a Proc or lambda as response body to `to_return_json`, the body is evaluated at the time of request and not at the time of `to_return_json` method invocation.

      Thanks to [Jason Karns](https://github.com/jasonkarns) for reporting.

# 3.19.0

  * Do not alter real (non-stubbed) request headers when handling em-http-request requests.

      Thanks to [Yoann Lecuyer](https://github.com/ylecuyer)

  * Fix matching stubs with HashExcludingMatcher

      Thanks to [Lucas Arnaud](https://github.com/lucasarnaud)

  * Remove development and test files from the gem package

      Thanks to [Orien Madgwick](https://github.com/orien)

  * Fix supported http client gem version checks.

      Thanks to [Marc Rohloff](https://github.com/marcrohloff) and [Roman Stražanec](https://github.com/romanstrazanec)

  * Non-string body passed to #to_return_json is now converted to JSON string.

      Thanks to [inkstak](https://github.com/inkstak)

  * `[::1]` is recognised as localhost e.g when passing `allow_localhost` option to `disable_net_connect!`

      Thanks to [Yuki Inoue](https://github.com/Yuki-Inoue)

  * Optimized `normalize_headers` for performance

      Thanks to [Brandon Weaver](https://github.com/baweaver)

  * Added Frozen string literal to files to optimise memory usage

      Thanks to [Josh Nichols](https://github.com/technicalpickles)

# 3.18.1

  * Reverted simplified connection handing in Net::HTTP adapter due to https://github.com/bblimke/webmock/issues/999

# 3.18.0

  * Net::BufferedIO is not replaced anymore.

    Thanks to [Ray Zane](https://github.com/rzane)

  * Simplified connection handing in Net::HTTP adapter.

    Thanks to [Ray Zane](https://github.com/rzane)

# 3.17.1

  * Fixed Syntax Error

    Thanks to [Mark Spangler](https://github.com/mspangler)

# 3.17.0

  * Minimum required Ruby version is 2.3

    Thanks to [Go Sueyoshi](https://github.com/sue445)

  * When using Net::HTTP, stubbed socket StubSocket#close and StubSocket#closed? behave more like the real sockets.

    Thanks to [Ray Zane](https://github.com/rzane)

  * Added `peeraddr`, `ssl_version` and `cipher` methods to stubbed sockets used by Net::HTTP.

    Thanks to [Ray Zane](https://github.com/rzane)

  * Added support for matching top-level array in JSON request body.

    E.g.

      ````
      stub_request(:post, 'www.example.com').with(body: [{a: 1}])
      ````

    Thanks to [Cedric Sohrauer](https://github.com/cedrics)

# 3.16.2

  * Minimum required Ruby version is 2.0.

# 3.16.0 (yanked)

  * Fix leaky file descriptors and reuse socket for persistent connections.

    Thanks to [Ray Zane](https://github.com/rzane)

  * Allow specifying for what URIs or hosts, Net::HTTP should connect on start.

    Thanks to [Ray Zane](https://github.com/rzane)

# 3.15.2

  * Minimum required Ruby version is 2.0.

# 3.15.0 (yanked)

  * fixed async-http adapter on Windows

    Thanks to [Pavel Rosický](https://github.com/ahorek)

  * Support for http.rb >= 5.0.2

    Thanks to [ojab](https://github.com/ojab)

  * Curb adapter supports headers with `:` character in the header value

    Thanks to [Giorgio Gambino](https://github.com/mrbuzz)

  * Support for matching body of JSON or application/x-www-form-urlencoded requests with content type header including charset.

    Thanks to [Timmitry](https://github.com/Timmitry)

  * Prevent double-wrapping http.rb features on non-stubbed requests

    Thanks to [Michael Fairley](https://github.com/michaelfairley)

# 3.14.0

  * Bump Addressable from 2.3.6 to 2.8.0

    Thanks to [Eduardo Hernandez](https://github.com/EduardoGHdez)

# 3.13.0

  * Support http.rb 5.x

    Thanks to [Will Storey](https://github.com/horgh)

# 3.12.2

  * Fixed em-http-request adapter to avoid calling middleware twice.

    Thanks to [Alex Vondrak](https://github.com/ajvondrak)

# 3.12.1

  * Fixed handling of URIs with IPv6 addresses with square brackets when in Net::HTTP adapter.

    Thanks to [Johanna Hartmann](https://github.com/JohannaHartmann)

# 3.12.0

  * Added support for handling custom JSON and XML content types e.g. 'application/vnd.api+json'

# 3.11.3

  * Fixed async-http adapter to only considered requests as real if they are real.

    Thanks to [Tony Schneider](https://github.com/tonywok) and [Samuel Williams](https://github.com/ioquatix)

# 3.11.2

  * Fix for Manticore streaming mode

    Thanks to [Oleksiy Kovyrin](https://github.com/kovyrin)

# 3.11.1

  * Compatibility with async-http 0.54+

    Thanks to [Jun Jiang](https://github.com/jasl)

# 3.11.0

  * Added support for `features` in http.rb adapter.

    Thanks to [Carl (ce07c3)](https://github.com/ce07c3)

# 3.10.0

  * Added option to global stubs to have lower priority than local stubs.

        WebMock.globally_stub_request(:after_local_stubs) do
          { body: "global stub body" }
        end

        stub_request(:get, "www.example.com").to_return(body: 'non-global stub body')

        expect(http_request(:get, "http://www.example.com/").body).to eq("non-global stub body")

    Thanks to [Marek Kasztelnik](https://github.com/mkasztelnik)

# 3.9.5

  * Prevent overwriting `teardown` method in Test::Unit

    Thanks to [Jesse Bowes](https://github.com/jessebs)

# 3.9.4

  * More intuitive error message when stubbed response body was provided as Hash

    Thanks to [Ben Koshy](https://github.com/BKSpurgeon)

# 3.9.3

  * Make httpclient_adapter thread-safe

    Thanks to [Adam Harwood](https://github.com/adam-harwood)

# 3.9.2

  * Made global stubs thread-safe

    Thanks to [Adam Harwood](https://github.com/adam-harwood)

# 3.9.1

  * Fixed support for passing `URI` objects as second argument of `stub_request`

    Thanks to [Ryan Kerr](https://github.com/leboshi)

## 3.9.0

  * Allow using a "callable" (like a proc) as URI pattern

        stub_request(:any, ->(uri) { true })

    Thanks to [John Hawthorn](https://github.com/jhawthorn)

  * Added stubbed IO on stubbed socket in Net::HTTP adapter.

    Thanks to [Thilo Rusche](https://github.com/trusche)

  * When 'webmock/rspec' is required, reset WebMock after all after(:each/example) hooks

    Thanks to [Andrew Stuntz](https://github.com/drews256)

  * Fixed `net_connect_allowed?` when invoked with no arguments, when there were any allowed URIs passed to `disable_net_connect?`.

    Thanks to [Lucas Uyezu](https://github.com/lucasuyezu)

  * Fixed async-http adapter which caused Async::HTTP::Client or Async::HTTP::Internet to hang and never return a response.

    Thanks to [Bruno Sutic](https://github.com/bruno-) and [Samuel Williams](https://github.com/ioquatix)

  * Fixed warning when using async-http adapter

    Thanks to [Bruno Sutic](https://github.com/bruno-)

  * Dropped support for Ruby 2.3 - EOL date: 2019-03-31

  * Dropped support for Ruby 2.4 - EOL date: 2020-03-31

  * Handling matching of Addressable::Template patterns that have an ip address without port and patterns that have ip address and don’t have schema and path.

    Thanks to [Rafael França](https://github.com/rafaelfranca) and [guppy0356](https://github.com/guppy0356)

## 3.8.3

  * Fixed problem introduced in version 3.4.2, which caused matching against Addressable::Template representing host part of the URI to raise an error.

    Thanks to [Vesa Laakso](https://github.com/valscion)

## 3.8.2

  * Support correct encoding parameter for HTTP.rb 2.x and earlier

    Thanks to [Alex Coomans](https://github.com/drcapulet)

## 3.8.1

  * Added support for mocking non-ASCII bodies when making requests with HTTP.rb

    Thanks to [Patrik Ragnarsson](https://github.com/dentarg)

## 3.8.0

  * Fixed options handling when initialising Async::HTTP::Client

    Thanks to [Samuel Williams](https://github.com/ioquatix)

  * Ruby 2.7 support.

    Thanks to [Ryan Davis](https://github.com/zenspider) and [Brandur](https://github.com/brandur)

## 3.7.6

  * Suppressed keyword argument warnings in Ruby 2.7 in async-http adapter.

    Thanks to [Koichi ITO](https://github.com/koic)

## 3.7.5

  * Suppress Excon warning generated by extra key

    Thanks to [Marco Costa](https://github.com/marcotc)

## 3.7.4

  * Resetting memoized response fields in Curb adapter.

    Thanks to [Andrei Sidorov](https://github.com/heretge)

## 3.7.3

  * Fix for http.rb. Allow passing an output buffer to HTTP::Response::Body#readpartial

    Thanks to [George Claghorn](https://github.com/georgeclaghorn)

  * Fixed Manticore adapter to invoke Manticore failure handler on stubbed timeout

    Thanks to [Alex Junger](https://github.com/alexJunger)

  * Added project metadata to the gemspec

    Thanks to [Orien Madgwick](https://github.com/orien)

## 3.7.2

  * Fixed handling of non UTF-8 encoded urls

    Thanks to [Rafael França](https://github.com/rafaelfranca)

  * Fixed "shadowing outer local variable" warning

    Thanks to [y-yagi](https://github.com/y-yagi)

## 3.7.1

  * Fixed Async::HTTP::Client adapter code to not cause Ruby warning

    Thanks to [y-yagi](https://github.com/y-yagi)

## 3.7.0

  * Support for Async::HTTP::Client

    Thanks to [Andriy Yanko](https://github.com/ayanko)

## 3.6.2

  * Fixed Patron adapter to handle HTTP/2 status line.

    Thanks to [Fábio D. Batista](https://github.com/fabiob)

## 3.6.1

  * Fixed issue with matching Addressable::Template without a period in the domain

    Thanks to [Eike Send](https://github.com/eikes)

  * Support for `write_timeout` in Net::HTTP

    Thanks to [Claudio Poli](https://github.com/masterkain)

  * Fixed issue with handling urls with ":80" or ":443" in the path.

    Thanks to [Csaba Apagyi](https://github.com/thisismydesign) for reporting and to [Frederick Cheung](https://github.com/fcheung) for fixing the issue.

## 3.6.0

  * Compatibility with the latest version of hashdiff gem, with constant changed from HashDiff to Hashdiff

    Thanks to [Jeff Felchner](https://github.com/jfelchner)

  * Added a hint to the error message raised when `with` method is called without args or a block.

    Thanks to [Adam Sokolnicki](https://github.com/asok)

  * Resetting configured HTTP method in Curb adapter after each request

    Thanks to [tiendo1011](https://github.com/tiendo1011)

  * Added `WebMock.enable_net_connect!` as an alias for `WebMock.allow_net_connect!`
    and `WebMock.disallow_net_connect!` as an alias for `WebMock.disable_net_connect!`

    Thanks to [SoonKhen OwYong](https://github.com/owyongsk)

  * Fixed handling of empty arrays as query params when using Faraday

    Thanks to [Ryan Moret](https://github.com/rcmoret)

## 3.5.1

  * Disabling TracePoint defined in Net::BufferedIO in case of exception being raised.

    Thanks to [Koichi Sasada](https://github.com/ko1)


## 3.5.0

  * Ruby 2.6.0 support

    Thanks to [Arkadiy Tetelman](https://github.com/arkadiyt)

  * Added `WebMock.reset_executed_requests!` method.

        stub_get = stub_request(:get, "www.example.com")
        Net::HTTP.get('www.example.com', '/')
        WebMock::RequestRegistry.instance.times_executed(stub_get.request_pattern)  # => 1
        reset_executed_requests!
        WebMock::RequestRegistry.instance.times_executed(stub_get.request_pattern)  # => 0

    Thanks to [Olia Kremmyda](https://github.com/oliakremmyda)

  * Performance improvements

    Thanks to [Pavel Rosický](https://github.com/ahorek)

## 3.4.2

  * Fixed `rbuf_fill` in Net::HTTP adapter to be thread-safe

    Thanks to [Arkadiy Tetelman](https://github.com/arkadiyt)

  * Fix invalid scheme error with Addressable::Template

    Thanks to [Kazato Sugimoto](https://github.com/uiureo)

## 3.4.1

 * When comparing url encoded body to a body from request stub, which was declared as hash, only String, Numeric and boolean hash values are stringified before the comparison.

    Thanks to [Lukas Pokorny](https://github.com/luk4s)

## 3.4.0

 * Ruby 2.6 support. Prevent `Net/ReadTimeout` error in Ruby 2.6

    Thanks to [Koichi ITO](https://github.com/koic)

 * Handling query params, which represent nested hashes with keys starting with non word characters.

    Thanks to [rapides](https://github.com/rapides) for reporting the issue.

 * Patron adapter handles PATCH requests with body.

    Thanks to [Mattia](https://github.com/iMacTia) for reporting the issue.

 * Allowing requests with url encoded body to be matched by request stubs declared with hash body with non-string values.

        stub_request(:post, "www.example.com").with(body: {"a" => 1, "b" => false})

        RestClient.post('www.example.com', 'a=1&b=false', :content_type => 'application/x-www-form-urlencoded') # ===> Success

    Thanks to [Kenny Ortmann](https://github.com/yairgo) for suggesting this feature.

 *  When request headers contain 'Accept'=>'application/json' and no registered stub matches the request, WebMock prints a suggested stub code with to_return body set to '{}'.

    Thanks to [redbar0n](https://github.com/redbar0n)

* Improved suggested stub output when the request stub only contains headers declaration.

    Thanks to [Olia Kremmyda](https://github.com/oliakremmyda)

* Fixed Curb adapter to handle `reset` method.

    Thanks tp [dinhhuydh](https://github.com/dinhhuydh) for reporting the issue.
    Thanks to [Olia Kremmyda](https://github.com/oliakremmyda) for fixing it.


## 3.3.0

 *  Better formatting of outputted request stub snippets, displayed on failures due to unstubbed requests.

    Thanks to [Olia Kremmyda](https://github.com/oliakremmyda)


## 3.2.1

 *  Fixed Ruby warning under Ruby 2.5

    Thanks to [Matt Brictson](https://github.com/mattbrictson)


## 3.2.0

 * Automatically disable WebMock after Rspec suite

    Thanks to [Michał Matyas](https://github.com/d4rky-pl)

 * Fixed bug when handling redirection using Curb.

    Thanks to [Olia Kremmyda](https://github.com/oliakremmyda)


## 3.1.1

  * Warning message is displayed only once when adding query params to URIAddressablePattern.

## 3.1.0

  * http.rb 3.0.0 compatibility

    Thanks to [Piotr Boniecki](https://github.com/Bonias)

  * Typhoeus 1.3.0 support

    Thanks to [NARUSE, Yui](https://github.com/nurse)

  * Added support for matching partial query params using hash_excluding

        stub_request(:get, "www.example.com").
          with(query: hash_excluding({"a" => "b"}))

        RestClient.get("http://www.example.com/?a=b")    # ===> Failure
        RestClient.get("http://www.example.com/?a=c")    # ===> Success

    Thanks to [Olexandr Hoshylyk](https://github.com/Warrior109)

  * Added MRI 2.3+ frozen string literal compatibility

    Thanks to [Pat Allan](https://github.com/pat)

  * Ensured that HTTPClient adapter does not yield block on empty response body if a block is provided

    Thanks to [NARUSE, Yui](https://github.com/nurse)

  * Fixed issue with `to_timeout` incorrectly raising `HTTP::ConnectionError` instead of `HTTP::TimeoutError` when using http.rb

    Thanks to [Rick Song](https://github.com/RickCSong)

  * Fixed problem with `response.connection.close` method being undefined when using http.rb

    Thanks to [Janko Marohnić](https://github.com/janko-m)

  * Fixed problem with matching Net::HTTP request header values assigned as numbers.

    Thanks to [Felipe Constantino de Oliveira](https://github.com/felipecdo) for reporting the issue.

  * Fixed problem with Net::HTTP adapter converting empty response body to nil for non 204 responses.

    Thanks to [Jeffrey Charles](https://github.com/jeffcharles) for reporting the issue.


## 3.0.1

  * Suppressed \`warning: \`&' interpreted as argument prefix\`

    Thanks to [Koichi ITO](https://github.com/koic)

## 3.0.0

  * Dropped support for Ruby 1.9.3

  * Using Ruby >= 1.9 hash key syntax in stub suggestions

    Thanks to [Tarmo Tänav](https://github.com/tarmo)

  * Add at_least matchers for fakeweb-style expectations

    Thanks to [Joe Marty](https://github.com/mltsy)

  * Fix against "can't modify frozen String' error when Ruby option `frozen_string_literal` is enabled.

    Thanks to [Chris Thomson](https://github.com/christhomson)

  * Handling `read_timeout` option in Net::HTTP in Ruby >= 2.4

    Thanks to [Christof Koenig](https://github.com/ckoenig)

  * `RequestRegistry` fix for `RuntimeError - can't add a new key into hash during iteration`

    Thanks to [Chung-Yi Chi](https://github.com/starsirius)

## 2.3.2

  * Restored support for Ruby 1.9.3 to comply with semantic versioning.

    Thanks to [Jordan Harband](https://github.com/ljharb) for reporting the problem.

## 2.3.1

  * Added support for Ruby 2.4

    Thanks to [Koichi ITO](https://github.com/koic)

  * Dropped support for Ruby 1.9.3

## 2.2.0

  * Added `refute_requested` as an alias for `assert_not_requested`

    Thanks to [Michael Grosser](https://github.com/grosser)

  * Raising `Net::OpenTimeout` instead of `Timeout::Error` if available when a request stub is declared `to_timeout`

    Thanks to [Gabe Martin-Dempesy](https://github.com/gabetax)

## 2.1.1

  * Added support for handling status messages in Excon responses.

    Thanks to [Tero Marttila](https://github.com/SpComb) for reporting the issue.

## 2.1.0

  * Added support for `on_debug` callback in Curb.

    Thanks to [Pavel Jurašek](https://github.com/pavel-jurasek-bcgdv-com)

  * Added support for PATCH requests using Curb.

    Thanks to [Pavel Jurašek](https://github.com/pavel-jurasek-bcgdv-com)

## 2.0.3

  * Handling headers passed as an Array to Curl::Easy

    Thanks to [Chelsea](https://github.com/grosscr) for reporting the issue.

  * Removed Ruby warnings.

    Thanks to [Aaron Kromer](https://github.com/cupakromer)

## 2.0.2

  * Using `Base64.strict_encode64` instead of `Base64.encode64` to handle long user:pass basic auth credentials

    Thanks to [Jonathan Schatz](https://github.com/modosc)

  * Fixed handling of Authorisation header provided as string instead of array when using em-http-request.

    Thanks to [Michael Richardson](https://github.com/TTransmit) for reporing the issue.

  * Ensured `WebMock.net_connect_explicit_allowed?` always returns boolean.

    Thanks tp [Jose Luis Honorato](https://github.com/jlhonora)

## 2.0.1

  * Added code responsible for loading em-http-request if available, which has been removed by mistake.

    Thanks to [Vasiliy](https://github.com/304)

  * WebMock loads "base64" if it's not yet loaded.

    Thanks to [Taiki Ono](https://github.com/taiki45).

## 2.0.0

  * `require 'webmock'` does not enable WebMock anymore. `gem 'webmock'` can now be safely added to a Gemfile and no http client libs will be modified when it's loaded. Call `WebMock.enable!` to enable WebMock.

    Please note that `require 'webmock/rspec'`, `require 'webmock/test_unit'`, `require 'webmock/minitest'` and `require 'webmock/cucumber'` still do enable WebMock.

  * Dropped support for Ruby < 1.9.3

  * Dropped support for em-http-request < 1.0.0

  * WebMock 2.0 does not match basic authentication credentials in the userinfo part of the url, with credentials passed in `Authorization: Basic ...` header anymore.
  It now treats the Authorization header and credentials in the userinfo part of a url as two completely separate attributes of a request.

  The following stub declaration, which used to work in WebMock 1.x, is not going to work anymore

        stub_request(:get, "user:pass@www.example.com")

        Net::HTTP.start('www.example.com') do |http|
          req = Net::HTTP::Get.new('/')
          req.basic_auth 'user', 'pass'
          http.request(req)
        end    # ===> Failure

  In order to stub a request with basic authentication credentials provided in the Authorization header, please use the following code:

        stub_request(:get, "www.example.com").with(basic_auth: ['user', 'pass'])

  or

        stub_request(:get, "www.example.com").
          with(headers: 'Authorization' => "Basic #{ Base64.strict_encode64('user:pass').chomp}")

  In order to stub a request with basic authentication credentials provided in the url, please use the following code:

        stub_request(:get, "user:pass@www.example.com")

        RestClient.get('user:pass@www.example.com')    # ===> Success

## 1.24.6

  * Fixed issue with RUBY_VERSION comparison using old RubyGems.

    Thanks to [Chris Griego](https://github.com/cgriego).

  * Support for http.rb >= 2.0.0

## 1.24.4

  * Fixed the issue with parsing query to a hash with nested array i.e. `a[][b][]=one&a[][c][]=two`

    Thanks to [Tim Diggins](https://github.com/timdiggins) for reporting the issue.
    Thanks to [Cedric Pimenta](https://github.com/cedricpim) for finding the solution.

## 1.24.3

  * Allow Net:HTTP headers keys to be provided as symbols if `RUBY_VERSION` >= 2.3.0

    Thanks to [Alex Kestner](https://github.com/akestner)

  * Added a clear message on an attempt to match a multipart encoded request body.
    WebMock doesn't support requests with multipart body... yet.

  * `WebMock.disable_net_connect` `:allow` option, provided as regexp, matches https URIs correctly.

  * `WebMock.disable_net_connect` `:allow` option can be set as a url string with scheme, host and port.

        WebMock.disable_net_connect!(:allow => 'https://www.google.pl')

    Thanks to [Gabriel Chaney](https://github.com/gabrieljoelc) for reporting the issue.

## 1.24.2

  * Improve parsing of params on request

    Thanks to [Cedric Pimenta](https://github.com/cedricpim)

## 1.24.1

  * HTTPClient adapter supports reading basic authentication credentials directly from Authorization header.

    Thanks to [Michiel Karnebeek](https://github.com/mkarnebeek)

## 1.24.0

  * Enabled support for Curb > 0.8.6

## 1.23.0

  * `WebMock.disable_net_connect` accepts `:allow` option with an object that responds to `#call`, receiving a `URI` object and returning a boolean:


        denylist = ['google.com', 'facebook.com', 'apple.com']
        allowed_sites = lambda{|uri|
          denylist.none?{|site| uri.host.include?(site) }
        }
        WebMock.disable_net_connect!(:allow => allowed_sites)

        RestClient.get('www.example.org', '/')  # ===> Allowed
        RestClient.get('www.facebook.com', '/') # ===> Failure
        RestClient.get('apple.com', '/')        # ===> Failure

    Thanks to [Pablo Brasero](https://github.com/pablobm)

  * Support for HTTPClient stream responses with body chunks

    Thanks to [Cedric Pimenta](https://github.com/cedricpim)


## 1.22.6

  * Fixes [issue](https://github.com/bblimke/webmock/issues/568) around
    WebMock restricting [Addressable](https://github.com/sporkmonger/addressable)
    version, based on Ruby 1.8.7 for all versions of Ruby.

    This change inverts that, and forces Ruby 1.8.7 users to specify in thier
    Gemfile an Addressable version < 2.4.0.

    Thanks to [PikachuEXE](https://github.com/PikachuEXE) and
    [Matthew Rudy Jacobs](https://github.com/matthewrudy).

## 1.22.5

  * Fixes [bug](https://github.com/bblimke/webmock/issues/565) where WebMock tries
    to alias a method that is deprecated in Ruby Versions > 1.9.2 ('sysread' for class 'StringIO')

    Thanks to [Marcos Acosta](https://github.com/mmaa) for discovering this bug.

## 1.22.4

  * Adds support for JSONClient (a subclass of HTTPClient)

    Thanks to [Andrew Kozin](https://github.com/nepalez)

  * Adds support for Ruby 2.3.0

    Thanks to [Charles Pence](https://github.com/cpence)

  * Adds support for [http](https://github.com/httprb/http) versions >= 1.0.0

    Thanks to [Alexey Zapparov](https://github.com/ixti)

  * Fixes support for Ruby 1.8.7 by restrciting Addressable version < 2.4.0

    Thanks to [Matthew Rudy Jacobs](https://github.com/matthewrudy)

## 1.22.3

  * Return "effective_url" attribute in Typhoeus::Response

    Thanks to [Senya](https://github.com/cmrd-senya)

## 1.22.2

  * Fix: prevents adding an extra =true to urls with parameters without values

    Thanks to [David Begin](https://github.com/davidbegin)

## 1.22.1

  * Adds Rack as a development dependency and removes require rack/utils in main lib.

    Thanks to [Keenan Brock](https://github.com/kbrock)

## 1.22.0

  All the credit for preparing this release go to [David Begin](https://github.com/davidbegin)!

  * Adds [Manticore](https://github.com/cheald/manticore) support.

      Thanks to [Mike Knepper](https://github.com/mikeknep), [David Abdemoulaie](https://github.com/hobodave)

  * Update to Show a hash diff for requests that have stubs with a body.

      Thanks to [yurivm](https://github.com/yurivm)

  * Update to mirror Net::HTTP handling of headers as symbols

  * Update to ignore non-comparable-values error when sorting
    query values, because sorting is just a convience.

      Thanks to [Magne Land](https://github.com/magneland)

  * Covert Boolean values to Strings when using them to define
    the body of a request.

      Thanks to [Krzysztof Rygielski](https://github.com/riggy)

  * Fixes WebMock's parsing Multibyte characters

      Thanks to [Zhao Wen](https://github.com/VincentZhao)

  * Updates to be compatible with httpclient 2.6.0

  * Converts keys from symbols to strings when for QueryMapper.to_query

      Thanks to [Ramon Tayag](https://github.com/ramontayag)

  * Restricts http.rb version to 0.7.3 for Ruby 1.8.7

  * Fixes issue emulating em-http-request's handling of multiple requests.

      Thanks to [Matt Palmer](https://github.com/mpalmer)

  * WebMock requires only the necessary parts of crack to avoid pulling in safe_yaml

      Thanks to [Johannes Schlumberger](https://github.com/spjsschl)

## 1.21.0

  * Support for http.rb >= 0.8.0

      Thanks to [Zachary Anker](https://github.com/zanker), [Aleksey V. Zapparov](https://github.com/ixti)

  * Support for http.rb 0.7.0

      Thanks to [Mattias Putman](https://github.com/challengee)

  * Added support for RSpec3-like `and_return`, `and_raise`, `and_timeout` syntax.

      Thanks to [Franky Wahl](https://github.com/frankywahl)

  * Restricted Curb support up to version 0.8.6. WebMock specs fail with Curb 0.8.7.

## 1.20.4

  * Fixed support for `hash_including` matcher in RSpec 3

## 1.20.3

  * `with` method raises error if provided without options hash and without block

  * `with` and `to_return` raise an error if invoked with invalid keys in options hash.

## 1.20.2

  * WebMock provides a helpful error message if an incompatible object is given as response body.

      Thanks to [Mark Lorenz](https://github.com/dapplebeforedawn)

## 1.20.1

  * `assert_requested` and `assert_not_requested` accept `at_least_times` and `at_most_times` options

      Thanks to [Dan Buettner](https://github.com/Capncavedan)

  * Silenced `instance variable undefined` warnings in Curb adapted.

      Thanks to [Sven Riedel](https://github.com/sriedel)

## 1.20.0

  * Add support for on_missing callback of Curb::Easy

      Thanks to [Tasos Stathopoulos](https://github.com/astathopoulos)

  * Add at_least_times and at_most_times matchers

      Thanks to [Dan Buettner](https://github.com/Capncavedan)

## 1.19.0

  * Fixed issue with Excon adapter giving warning message when redirects middleware was enabled.

      Thanks to [Theo Hultberg](https://github.com/iconara) for reporting that.

  * Fixed issue with `undefined method 'valid_request_keys' for Excon::Utils:Module`

      Thanks to [Pablo Jairala](https://github.com/davidjairala)

  * Fixed query mapper to encode `'one' => ['1','2']` as `'one[]=1&one[]=2'`.

      Thanks to [Insoo Buzz Jung](https://github.com/insoul)

  * Improved cookies support for em-http-request

      Thanks to [Carlos Alonso Pérez](https://github.com/calonso)

  * Fix HTTP Gem adapter to ensure uri attribute is set on response object.

      Thanks to [Aleksey V. Zapparov](https://github.com/ixti)

  * Fixed HTTPClient adapter. The response header now receives `request_method`, `request_uri`, and `request_query` transferred from request header

      Thanks to [trlorenz](https://github.com/trlorenz)

  * Query mapper supports nested data structures i.e. `{"first" => [{"two" => [{"three" => "four"}, "five"]}]}`

      Thanks to [Alexander Simonov](https://github.com/simonoff)

  * Fixed compatibility with latest versions of Excon which don't define `VALID_REQUEST_KEYS` anymore.

      Thanks to [Pablo Jairala](https://github.com/davidjairala)

  * Request method is always a symbol is request signatures. This fixes the issue of WebMock not matching Typhoeus requests with request method defined as string.

      Thanks to [Thorbjørn Hermanse](https://github.com/thhermansen)

  * Stubbing instructions which are displayed when no matching stub is found, can be disabled with `Config.instance.show_stubbing_instructions = false`

      Thanks to [Mark Lorenz](https://github.com/dapplebeforedawn)

  * Notation used for mapping query strings to data structure can be configured i.e. `WebMock::Config.instance.query_values_notation = :subscript`. This allows setting `:flat_array` notation which supports duplicated parameter names in query string.

      Thanks to [tjsousa](https://github.com/tjsousa)

## 1.18.0

* Updated dependency on Addressable to versions >= 2.3.6

* Added support for matching uris using RFC 6570 (URI Templates)

        uri_template = Addressable::Template.new "www.example.com/{id}/"
        stub_request(:any, uri_template)

  Thanks to [Max Lincoln](https://github.com/maxlinc)

* Fixed content length calculation for Rack responses with UTF8 body

  Thanks to [Oleg Gritsenko](https://github.com/Claster)

* Add missing Curl::Easy aliases

  Thanks to [Hwan-Joon Choi](https://github.com/hc5duke)

* HTTP Gem >= 0.6.0 compatibility

  Thanks to [Aleksey V. Zapparov](https://github.com/ixti)

* Minitest 4 and 5 compatibility.

  Thanks to [SHIBATA Hiroshi](https://github.com/hsbt)

## 1.17.4

* Update matchers for RSpec 3's matcher protocol

  Thanks to [Rob Olson](https://github.com/robolson)

## 1.17.3

* Fixed issue with Rack response removing 'Content-Type' header

  Thanks to [Bo Jeanes](https://github.com/bjeanes) and [Matthew Conway](https://github.com/mattonrails)

## 1.17.2

* Support for chunked responses in Curb

  Thanks to [Zachary Belzer](https://github.com/zbelzer)

* Fixed handling of request body passed as a hash to `Typhoeus.post`

  Thanks to [Mason Chang](https://github.com/changmason) for reporting.

## 1.17.1

* Added missing license statements.

  Thanks to [Praveen Arimbrathodiyil](https://github.com/pravi)

## 1.17.0

* HTTP gem support!

  Thanks to [Aleksey V. Zapparov](https://github.com/ixti)

* Limited Excon gem requirement to version < 0.30 until the compatibility with version > 0.30.0 is fixed.

  Thanks to [Aleksey V. Zapparov](https://github.com/ixti)

* Fixed issue where empty query key caused a `TypeError`

  Thanks to [Jon Rowe](https://github.com/JonRowe)

* Handling Typhoeus `on_headers` and `on_body` params.

  Thanks to [Matt Burke](https://github.com/spraints)

## 1.16.1

* Fixed "NameError: uninitialized constant WebMock::Response::Pathname" issue.

  Thanks to [Alex Stupakow and Karen Wang](https://github.com/stupakov) for the fix.

## 1.16.0

* Allow a Pathname to be passed as a Response body

        stub_request(:get, /example.com/).to_return(
          body: Rails.root.join('test/fixtures/foo.txt')
        )

  Thanks to [Ben Pickles](https://github.com/benpickles)

* `hash_including` matcher can be initialized with empty keys to match any values.

        stub_request(:post, "www.example.com").with(:body => hash_including(:a, :b => {'c'}))
        RestClient.post('www.example.com', '{"a":"1","b":"c"}', :content_type => 'application/json')

  Thanks to [Stefano Uliari](https://github.com/steookk)

## 1.15.2

*  Fixed `hash_including` to accept a splat of solitary keys.

   Thanks to [Tamir Duberstein](https://github.com/tamird) and [https://github.com/strongriley](https://github.com/strongriley)

## 1.15.0

* Excon >= 0.27.5 compatibility.

  Thanks to [Brian D. Burns](https://github.com/burns)

## 1.14.0

* Handling non UTF-8 characters in query params.

  Thanks to [Florian Dütsch](https://github.com/der-flo) for reporting the issue.

* Added support for `request_block` param in Excon

  Thanks to [Dmitry Gutov](https://github.com/dgutov) for reporting the issue.

* Fixed compatibility with latest Curb

  Thanks to [Ian Lesperance](https://github.com/elliterate) and [Matthew Horan](https://github.com/mhoran)

* Triggering errbacks assynchronously in em-http-request adapter.

  Thanks to [Ian Lesperance](https://github.com/elliterate) and [Matthew Horan](https://github.com/mhoran)

* Handling query params with a hashes nested inside arrays.

  Thanks to [Ian Asaff](https://github.com/montague)

* Changed NetConnectNotAllowedError to inherit from Exception to allow it to bubble up into a test suite.

  Thanks to [Daniel van Hoesel](https://github.com/s0meone)

* HTTPClient adapter is thread safe.

  Thanks to [Tom Beauvais](https://github.com/tbeauvais)

## 1.13.0

* Net::HTTP::Persistent compatibility.
  WebMock doesn't disconnect previously started connections upon a request anymore.


## 1.12.3

* Fixed issue with handling Addressable::URI with query params passed to `Net::HTTP.get_response`

  Thanks to [Leif Bladt](https://github.com/leifbladt)

* Fixed HTTPClient adapter to not raise an error if a request with multipart body is executed.

## 1.12.2

* Fixed issue with handling request.path when Addressable::URI is passed to #request instead of URI with Ruby 2.0.

  Thanks to [Leif Bladt](https://github.com/leifbladt)

* Accept integers as query param values in request stubs

  i.e. `stub_request(:get, /.*/).with(:query => {"a" => 1})`

  Thanks to [Mitsutaka Mimura](https://github.com/takkanm)

## 1.12.1

* Fixed Minitest < 5.0 compatibility

  Thanks to [Alex Tomlins](https://github.com/alext) for reporting the issue.

## 1.12.0

* Not using Gem spec anymore to check loaded Curb version.

* `WebMock.disable_net_connect!` now accepts array of regexps as allow param:

  i.e. `WebMock.disable_net_connect!(:allow => [/google.com/, /yahoo.com/])`

  Thanks to [Bastien Vaucher](https://github.com/bastien)

* Fixed `on_header` Curb callback behaviour in Curb adapter

  Thanks to [Joel Chippindale](https://github.com/mocoso)

* Fixed aws-sdk compatibility with Ruby 2.0, by supporting `continue_timeout` accessor on Net::HTTP socket.

   Thanks to [Lin Jen-Shin](https://github.com/godfat)

* Fixed WebMock::Server to not give "log writing failed. can't be called from trap context" warning with Ruby 2.0

   Thanks to [Murahashi Sanemat Kenichi](https://github.com/sanemat)

* Added support for EM-HTTP-Request streaming data off disk feature.

   Thanks to [Lin Jen-Shin](https://github.com/godfat)

* Added compatibility with Minitest 5

   Thanks to [Tim Kurvers](https://github.com/timkurvers)

* Excon >= 0.22 compatibility.

* README has nice sytnax hightlighting and fixed code styling!

   Thanks to [Ilya Vassilevsky](https://github.com/vassilevsky)

* Compatibility with Rails 4 `rack.session.options`

   Thanks to [gotwalt](https://github.com/gotwalt)

## 1.11.0

* Excon >= 0.17 support.

  Thanks to [Nathan Sutton](https://github.com/nate) for reporting this issue and to [Wesley Beary](https://github.com/geemus) and [Myron Marston](https://github.com/myronmarston) for help.

## 1.10.2

* '+' in request path is treated as plus, but in query params always as a space.

## 1.10.1

* '+' in request body is still treated as a space. This fixes a bug introduced in previous version.

  Thanks to [Erik Michaels-Ober](https://github.com/sferik) for reporting this problem.

* Fixed issue: response body declared as Proc was not evaluated again on subsequent requests.

  Thanks to [Rick Fletcher](https://github.com/rfletcher) for reporting this issue.

## 1.10.0

* '+' in query params is not treated as space anymore and is encoded as %2B

  Thanks to [goblin](https://github.com/goblin) for reporting this issue.

* added `remove_request_stub` method to the api to allow removing unused stubs i.e.

        stub_get = stub_request(:get, "www.example.com")
        remove_request_stub(stub_get)

* `assert_requested` and `assert_not_requested` raise an error if a stub object is provided together with a block.

## 1.9.3

* Fixed issue with unavailable constant Mutex in Ruby < 1.9

  Thanks to [Lucas Dohmen](https://github.com/moonglum) for reporting this issue.

## 1.9.2

* Added support for Excon's :response_block parameter

  Thanks to [Myron Marston](https://github.com/myronmarston) for reporting this issue.

## 1.9.1

* Fix 'rack.errors' not being set for Rack apps

  Thanks to [Alex Grant](https://github.com/grantovich)

* Added support for minitest assertions count

  Thanks to [Mokevnin Kirill](https://github.com/mokevnin)

* Fixed issues with registering http requests in multi-threaded environments

  Thanks to [Tom Beauvais](https://github.com/tbeauvais)

* Bumped Crack version to >=0.3.2

  Thanks to [Jake Benilov](https://github.com/benilovj)

* Fixed issues in Typhoeus 0.6. Defaulted method to GET when no method specified.

  Thanks to [Hans Hasselberg](https://github.com/i0rek)

* Add license information to the gemspec

  Thanks to [Jordi Massaguer Pla](https://github.com/jordimassaguerpla) and [Murahashi Sanemat Kenichi](https://github.com/sanemat)

* Added support for :expects option in Excon adapter

  Thanks to [Evgeniy Dolzhenko](https://github.com/dolzenko)

* Fixed Faye compatibility by treating StringIO in Net::HTTP adapter properly

  Thanks to [Pavel Forkert](https://github.com/fxposter)

* Updated VCR link

  Thanks to [Rex Feng](https://github.com/xta)

## 1.9.0

* Added support for Typhoeus >= 0.5.0 and removed support for Typhoeus < 0.5.0.

  Thanks to [Hans Hasselberg](https://github.com/i0rek)

## 1.8.11

* Fix excon adapter to handle `:body => some_file_object`

  Thanks to [Myron Marston](https://github.com/myronmarston)

## 1.8.10

* em-http-request fix. After request callbacks are correctly invoked for 3xx responses,
  when :redirects option is set.

    Thanks to [Myron Marston](https://github.com/myronmarston) for reporting that issue.

* Fixed compatibility with Net::HTTP::DigestAuth

    Thanks to [Jonathan Hyman](https://github.com/jonhyman) for reporting that issue.

* Fixed problem in em-http-request 0.x appending the query to the client URI twice.

    Thanks to [Paweł Pierzchała](https://github.com/wrozka)

## 1.8.9

* Fixed problem with caching nil responses when the same HTTPClient instance is used.

    Thanks to [Myron Marston](https://github.com/myronmarston)

* Added support for Addressable >= 2.3.0. Addressable 2.3.0 removed support for multiple query value notations and broke backwards compatibility.

    https://github.com/sporkmonger/addressable/commit/f51e290b5f68a98293327a7da84eb9e2d5f21c62
    https://github.com/sporkmonger/addressable/issues/77


## 1.8.8

* Fixed Net::HTTP adapter so that it returns `nil` for an empty body response.

    Thanks to [Myron Marston](https://github.com/myronmarston)

* Gemspec defines compatibility with Addressable ~> 2.2.8, not >= 2.3.0

* Specs compatibility with Typhoeus 0.4.0

    Thanks to [Hans Hasselberg](https://github.com/i0rek)

* Handling content types that specify a charset

    Thanks to [Kevin Glowacz](https://github.com/kjg)

* Fixed em-http-request adapter to correctly fetch authorization header from a request

    Thanks to [Julien Boyer](https://github.com/chatgris)

* Fixing travis-ci image to report master's status

    Thanks to [Ryan Schlesinger](https://github.com/ryansch)

* Fixed problem with em-http-request callback triggering if there were other EM::Deferred callbacks registered

    Thanks to [Jon Leighton](https://github.com/jonleighton)

* Fixed problem with em-http-request appending the query to the URI a second time, and
the parameters are repeated.

    Thanks to [Jon Leighton](https://github.com/jonleighton)

## 1.8.7

* Compatibility with RSpec >= 2.10

    Thanks to [erwanlr](https://github.com/erwanlr) for reporting this issue.

* Add missing required rack environment variable SCRIPT_NAME

    Thanks to [Eric Oestrich](https://github.com/oestrich)

* Fixed warnings due to @query_params not being initialized

    Thanks to [Ben Bleything](https://github.com/bleything)

## 1.8.6

* Pass through SERVER_PORT when stubbing to rack

    Thanks to [Eric Oestrich](https://github.com/oestrich)

* Fixed problem with missing parenthesis in `WebMock#net_connect_allowed?` conditions.

    Thanks to [aindustries](https://github.com/aindustries)

## 1.8.5

* WebMock::RackResponse supports basic auth

    Thanks to [jugyo](https://github.com/jugyo)

## 1.8.4

* Warning message is printed when an unsupported version of a http library is loaded.

    Thanks to [Alexander Staubo](https://github.com/alexstaubo) for reporting the problem and to [Myron Marston](https://github.com/myronmarston) for a help with solution.

## 1.8.3

* Fixed compatibility with latest em-http-request

    Thanks to [Paul Cortens](https://github.com/thoughtless)

## 1.8.2

* Prevent Webmock `hash_including` from overriding RSpec version 1 `hash_including` method.

    Thanks to [Joe Karayusuf](https://github.com/karayusuf)

* Ensured WebMock handles RSpec 1 `hash_including` matcher for matching query params and body.

## 1.8.1

* Ensured WebMock doesn't interfere with `em-synchrony`, when `em-synchrony/em-http` is not included.

    Thanks to [Nick Recobra](https://github.com/oruen)

* Improved README

    Thanks to [Jordan Elver](https://github.com/jordelver)


## 1.8.0

* Matching request body against partial hash.

        stub_http_request(:post, "www.example.com").
                with(:body => hash_including({:data => {:a => '1', :b => 'five'}}))

        RestClient.post('www.example.com', "data[a]=1&data[b]=five&x=1",
        :content_type => 'application/x-www-form-urlencoded')    # ===> Success

        request(:post, "www.example.com").
        with(:body => hash_including({:data => {:a => '1', :b => 'five'}}),
        :headers => 'Content-Type' => 'application/json').should have_been_made         # ===> Success

    Thanks to [Marnen Laibow-Koser](https://github.com/marnen) for help with this solution

* Matching request query params against partial hash.

        stub_http_request(:get, "www.example.com").with(:query => hash_including({"a" => ["b", "c"]}))

        RestClient.get("http://www.example.com/?a[]=b&a[]=c&x=1") # ===> Success

        request(:get, "www.example.com").
          with(:query => hash_including({"a" => ["b", "c"]})).should have_been_made  # ===> Success

* Added support for Excon.

    Thanks to [Dimitrij Denissenko](https://github.com/dim)

* Added support for setting expectations on the request stub with `assert_requested`

        stub_get = stub_request(:get, "www.example.com")
        stub_post = stub_request(:post, "www.example.com")

        Net::HTTP.get('www.example.com', '/')

        assert_requested(stub_get)
        assert_not_requested(stub_post)

    Thanks to [Nicolas Fouché](https://github.com/nfo)

* `WebMock.disable_net_connect!` accepts `RegExp` as `:allow` parameter

    Thanks to [Frank Schumacher](https://github.com/thenoseman)

* Ensure multiple values for the same header can be recorded and played back

    Thanks to [Myron Marston](https://github.com/myronmarston)

* Updated dependency on Addressable to version >= 2.2.7 to handle nested hash query values. I.e. `?one[two][three][]=four&one[two][three][]=five`

* Fixed compatibility with Curb >= 0.7.16 This breaks compatibility with Curb < 0.7.16

* Fix #to_rack to handle non-array response bodies.

    Thanks to [Tammer Saleh](https://github.com/tsaleh)

* Added `read_timeout` accessor to StubSocket which fixes compatibility with aws-sdk

    Thanks to [Lin Jen-Shin](https://github.com/godfat)

* Fix warning "instance variable @query_params not initialized"

    Thanks to [Joe Van Dyk](https://github.com/joevandyk)

* Using bytesize of message instead of its length for content-length header in em-http-request adapter.
  This fixes a problem with messages getting truncated in Ruby >= 1.9

    Thanks to [Mark Abramov](https://github.com/markiz)

* Fixed problem with body params being matched even if params were different.

    Thanks to [Evgeniy Dolzhenko](https://github.com/dolzenko) for reporting this issue.

## 1.7.10

* Yanked 1.7.9 and rebuilt gem on 1.8.7 to deal with syck/psych incompatibilties in gemspec.

## 1.7.9

* Fixed support for native Typhoeus timeouts.

    Thanks to [Albert Llop](https://github.com/mrsimo)

* Fixed problem with WebMock and RSpec compatibility on TeamCity servers. See [this article](http://www.coding4streetcred.com/blog/post/Issue-RubyMine-31-Webmock-162-and-%E2%80%9CSpecconfigure%E2%80%9D-curse.aspx) for more details.

    Thanks to [Christopher Pickslay](https://github.com/chrispix) from [Two Bit Labs](https://github.com/twobitlabs)


## 1.7.8

* Fix each adapter so that it calls a `stub.with` block only once per
  request. Previously, the block would be called two or three times per
  request [Myron Marston](https://github.com/myronmarston).

## 1.7.7 - RuPy 2011 release

* Passing response object to a block passed to `HTTPClient#do_get_block`. This fixes `HTTPClient.get_content` failures. [issue 130](https://github.com/bblimke/webmock/pull/130)

    Thanks to [Chris McGrath](https://github.com/chrismcg)

* Cleaned up ruby warnings when running WebMock code with `-w`.

    Thanks to [Stephen Celis](https://github.com/stephencelis)

* Curb adapter now correctly calls on_failure for 4xx response codes.

    Thanks to [Eugene Pimenov](https://github.com/libc)

## 1.7.6

* Support for the HTTPClient's request_filter feature

   Thanks to [Roman Shterenzon](https://github.com/romanbsd)

## 1.7.5

* Added support for Patron 0.4.15. This change is not backward compatible so please upgrade Patron to version >= 0.4.15 if you want to use it with WebMock.

   Thanks to [Andreas Garnæs](https://github.com/andreas)

## 1.7.4

* Added support for matching EM-HTTP-Request requests with body declared as a Hash

   Thanks to [David Yeu](https://github.com/daveyeu)

## 1.7.3

* Added `Get`, `Post`, `Delete`, `Put`, `Head`, `Option` constants to replaced `Net::HTTP` to make it possible to marshal objects with these constants assigned to properties. This fixed problem with `tvdb_party` gem which serializes HTTParty responses.

  Thanks to [Klaus Hartl](https://github.com/carhartl) for reporting this issue.

## 1.7.2

* Redefined `const_get` and `constants` methods on the replaced `Net::HTTP` to return same values as original `Net::HTTP`

## 1.7.1

* Redefined `const_defined?` on the replaced `Net::HTTP` so that it returns true if constant is defined on the original `Net::HTTP`. This fixes problems with `"Net::HTTP::Get".constantize`.

   Thanks to [Cássio Marques](https://github.com/cassiomarques) for reporting the issue and to [Myron Marston](https://github.com/myronmarston) for help with the solution.

## 1.7.0

* Fixed Net::HTTP adapter to not break normal Net::HTTP behaviour when network connections are allowed. This fixes **selenium-webdriver compatibility**!!!

* Added support for EM-HTTP-Request 1.0.x and EM-Synchrony. Thanks to [Steve Hull](https://github.com/sdhull)

* Added support for setting expectations to on a stub itself i.e.

        stub = stub_request(:get, "www.example.com")
        # ... make requests ...
        stub.should have_been_requested

  Thanks to [Aidan Feldman](https://github.com/afeld)

* Minitest support! Thanks to [Peter Higgins](https://github.com/phiggins)

* Added support for Typhoeus::Hydra

* Added support for `Curb::Easy#http_post` and `Curb::Easy#http_post` with multiple arguments. Thanks to [Salvador Fuentes Jr](https://github.com/fuentesjr) and [Alex Rothenberg](https://github.com/alexrothenberg)

* Rack support. Requests can be stubbed to respond with a Rack app i.e.

        class MyRackApp
          def self.call(env)
            [200, {}, ["Hello"]]
          end
        end

        stub_request(:get, "www.example.com").to_rack(MyRackApp)

        RestClient.get("www.example.com") # ===> "Hello"


    Thanks to [Jay Adkisson](https://github.com/jayferd)

* Added support for selective disabling and enabling of http lib adapters

        WebMock.disable!                         #disable WebMock (all adapters)
        WebMock.disable!(:except => [:net_http]) #disable WebMock for all libs except Net::HTTP
        WebMock.enable!                          #enable WebMock (all adapters)
        WebMock.enable!(:except => [:patron])    #enable WebMock for all libs except Patron

* The error message on an unstubbed request shows a code snippet with body as a hash when it was in url encoded form.

        > RestClient.post('www.example.com', "data[a]=1&data[b]=2", :content_type => 'application/x-www-form-urlencoded')

        WebMock::NetConnectNotAllowedError: Real HTTP connections are disabled....

        You can stub this request with the following snippet:

        stub_request(:post, "http://www.example.com/").
          with(:body => {"data"=>{"a"=>"1", "b"=>"2"}},
               :headers => { 'Content-Type'=>'application/x-www-form-urlencoded' }).
          to_return(:status => 200, :body => "", :headers => {})

    Thanks to [Alex Rothenberg](https://github.com/alexrothenberg)

* The error message on an unstubbed request shows currently registered request stubs.

        > stub_request(:get, "www.example.net")
        > stub_request(:get, "www.example.org")
        > RestClient.get("www.example.com")
        WebMock::NetConnectNotAllowedError: Real HTTP connections are disabled....

        You can stub this request with the following snippet:

        stub_request(:get, "http://www.example.com/").
          to_return(:status => 200, :body => "", :headers => {})

        registered request stubs:

        stub_request(:get, "http://www.example.net/")
        stub_request(:get, "http://www.example.org/")

    Thanks to [Lin Jen-Shin](https://github.com/godfat) for suggesting this feature.

* Fixed problem with matching requests with json body, when json strings have date format. Thanks to [Joakim Ekberg](https://github.com/kalasjocke) for reporting this issue.

* WebMock now attempts to require each http library before monkey patching it. This is to avoid problem when http library is required after WebMock is required. Thanks to [Myron Marston](https://github.com/myronmarston) for suggesting this change.

* External requests can be disabled while allowing selected ports on selected hosts

        WebMock.disable_net_connect!(:allow => "www.example.com:8080")
        RestClient.get("www.example.com:80") # ===> Failure
        RestClient.get("www.example.com:8080")  # ===> Allowed.

    Thanks to [Zach Dennis](https://github.com/zdennis)

* Fixed syntax error in README examples, showing the ways of setting request expectations. Thanks to [Nikita Fedyashev](https://github.com/nfedyashev)


**Many thanks to WebMock co-maintainer [James Conroy-Finn](https://github.com/jcf) who did a great job maintaining WebMock on his own for the last couple of months.**

## 1.6.4

This is a quick slip release to regenerate the gemspec. Apparently
jeweler inserts dependencies twice if you use the `gemspec` method in
your Gemfile and declare gem dependencies in your gemspec.

https://github.com/technicalpickles/jeweler/issues/154

josevalim:

> This just bit me. I just released a gem with the wrong dependencies
> because I have updated jeweler. This should have been opt-in,
> otherwise a bunch of people using jeweler are going to release gems
> with the wrong dependencies because you are automatically importing
> from the Gemfile.

## 1.6.3

* Update the dependency on addressable to get around an issue in v2.2.5.
  Thanks to [Peter Higgins](https://github.com/phiggins).

* Add support for matching parameter values using a regular expression
  as well as a string. Thanks to [Oleg M Prozorov](https://github.com/oleg).

* Fix integration with httpclient as the internal API has changed.
  Thanks to [Frank Prößdorf](https://github.com/endor).

* Ensure Curl::Easy#content_type is always set. Thanks to [Peter
  Higgins](https://github.com/phiggins).

* Fix bug with em-http-request adapter stubbing responses that have a
  chunked transfer encoding. Thanks to [Myron
  Marston](https://github.com/myronmarston).

* Fix a load of spec failures with Patron, httpclient, and specs that
  depended on the behaviour of example.com. Thanks to [Alex
  Grigorovich](https://github.com/grig).

## 1.6.2

* Em-http-request adapter sets `last_effective_url` property. Thanks to [Sam Stokes](https://github.com/samstokes).

* Curb adapter supports `Curb::Easy#http_post` and `Curb::Easy#http_put` without arguments (by setting `post_body` or `put_data` beforehand). Thanks to [Eugene Bolshakov](https://github.com/eugenebolshakov)

## 1.6.1

* Fixed issue with `webmock/rspec` which didn't load correctly if `rspec/core` was already required but `rspec/expectations` not.

## 1.6.0

* Simplified integration with Test::Unit, RSpec and Cucumber. Now only a single file has to be required i.e.

                require 'webmock/test_unit'
                require 'webmock/rspec'
                require 'webmock/cucumber'

* The error message on unstubbed request now contains code snippet which can be used to stub this request. Thanks to Martyn Loughran for suggesting this feature.

* The expectation failure message now contains a list of made requests. Thanks to Martyn Loughran for suggesting this feature.

* Added `WebMock.print_executed_requests` method which can be useful to find out what requests were made until a given point.

* em-http-request adapter is now activated by replacing EventMachine::HttpRequest constant, instead of monkeypatching the original class.

 This technique is borrowed from em-http-request native mocking module. It allows switching WebMock adapter on an off, and using it interchangeably with em-http-request native mocking i.e:

                EventMachine::WebMockHttpRequest.activate!
                EventMachine::WebMockHttpRequest.deactivate!

        Thanks to Martyn Loughran for suggesting this feature.

* `WebMock.reset_webmock` is deprecated in favour of new `WebMock.reset!`

* Fixed integration with Cucumber. Previously documented example didn't work with new versions of Cucumber.

* Fixed stubbing requests with body declared as a hash. Thanks to Erik Michaels-Ober for reporting the issue.

* Fixed issue with em-http-request adapter which didn't work when :query option value was passed as a string, not a hash. Thanks to Chee Yeo for reporting the issue.

* Fixed problem with assert_requested which didn't work if used outside rspec or test/unit

* Removed dependency on json gem

## 1.5.0

* Support for dynamically evaluated raw responses recorded with `curl -is` <br/>
  i.e.

                `curl -is www.example.com > /tmp/www.example.com.txt`
                stub_request(:get, "www.example.com").to_return(lambda { |request| File.new("/tmp/#{request.uri.host.to_s}.txt" }))

* `:net_http_connect_on_start` option can be passed to `WebMock.allow_net_connect!` and `WebMock.disable_net_connect!` methods, i.e.

                WebMock.allow_net_connect!(:net_http_connect_on_start => true)

  This forces WebMock Net::HTTP adapter to always connect on `Net::HTTP.start`. Check 'Connecting on Net::HTTP.start' in README for more information.

  Thanks to Alastair Brunton for reporting the issue and for fix suggestions.

* Fixed an issue where Patron spec tried to remove system temporary directory.
  Thanks to Hans de Graaff

* WebMock specs now use RSpec 2

* `rake spec NO_CONNECTION=true` can now be used to only run WebMock specs which do not make real network connections

## 1.4.0

* Curb support!!! Thanks to the awesome work of Pete Higgins!

* `include WebMock` is now deprecated to avoid method and constant name conflicts. Please `include WebMock::API` instead.

* `WebMock::API#request` is renamed to `WebMock::API#a_request` to prevent method name conflicts with i.e. Rails controller specs.
  WebMock.request is still available.

* Deprecated `WebMock#request`, `WebMock#allow_net_connect!`, `WebMock#net_connect_allowed?`, `WebMock#registered_request?`, `WebMock#reset_callbacks`, `WebMock#after_request` instance methods. These methods are still available, but only as WebMock class methods.

* Removed `WebMock.response_for_request` and `WebMock.assertion_failure` which were only used internally and were not documented.

* :allow_localhost => true' now permits 0.0.0.0 in addition to 127.0.0.1 and 'localhost'. Thanks to Myron Marston and Mike Gehard for suggesting this.

* Fixed issue with both RSpec 1.x and 2.x being available.

  WebMock now tries to use already loaded version of RSpec (1.x or 2.x). Previously it was loading RSpec 2.0 if available, even if RSpec 1.3 was already loaded.

  Thanks to Hans de Graaff for reporting this.

* Changed runtime dependency on Addressable version 2.2.2 which fixes handling of percent-escaped '+'

## 1.3.5

* External requests can be disabled while allowing selected hosts. Thanks to Charles Li and Ryan Bigg

  This feature was available before only for localhost with `:allow_localhost => true`

        WebMock.disable_net_connect!(:allow => "www.example.org")

        Net::HTTP.get('www.something.com', '/')   # ===> Failure

        Net::HTTP.get('www.example.org', '/')      # ===> Allowed.

* Fixed Net::HTTP adapter so that it preserves the original behavior of Net::HTTP.

  When making a request with a block that calls #read_body on the request,
  Net::HTTP causes the body to be set to a Net::ReadAdapter, but WebMock was causing the body to be set to a string.

## 1.3.4

* Fixed Net::HTTP adapter to handle cases where a block with `read_body` call is passed to `request`.
  This fixes compatibility with `open-uri`. Thanks to Mark Evans for reporting the issue.

## 1.3.3

* Fixed handling of multiple values for the same response header for Net::HTTP. Thanks to Myron Marston for reporting the issue.

## 1.3.2

* Fixed compatibility with EM-HTTP-Request >= 0.2.9. Thanks to Myron Marston for reporting the issue.

## 1.3.1

* The less hacky way to get the stream behaviour working for em-http-request. Thanks to Martyn Loughran

* Fixed issues where Net::HTTP was not accepting valid nil response body. Thanks to Muness Alrubaie

## 1.3.0

* Added support for [em-http-request](http://github.com/igrigorik/em-http-request)

* Matching query params using a hash

        stub_http_request(:get, "www.example.com").with(:query => {"a" => ["b", "c"]})

        RestClient.get("http://www.example.com/?a[]=b&a[]=c") # ===> Success

        request(:get, "www.example.com").with(:query => {"a" => ["b", "c"]}).should have_been_made  # ===> Success

* Matching request body against a hash. Body can be URL-Encoded, JSON or XML.

  (Thanks to Steve Tooke for the idea and a solution for url-encoded bodies)

        stub_http_request(:post, "www.example.com").
                with(:body => {:data => {:a => '1', :b => 'five'}})

        RestClient.post('www.example.com', "data[a]=1&data[b]=five",
        :content_type => 'application/x-www-form-urlencoded')    # ===> Success

        RestClient.post('www.example.com', '{"data":{"a":"1","b":"five"}}',
        :content_type => 'application/json')    # ===> Success

        RestClient.post('www.example.com', '<data a="1" b="five" />',
                :content_type => 'application/xml' )    # ===> Success

        request(:post, "www.example.com").
        with(:body => {:data => {:a => '1', :b => 'five'}},
        :headers => 'Content-Type' => 'application/json').should have_been_made         # ===> Success

* Request callbacks (Thanks to Myron Marston for all suggestions)

    WebMock can now invoke callbacks for stubbed or real requests:

        WebMock.after_request do |request_signature, response|
          puts "Request #{request_signature} was made and #{response} was returned"
        end

    invoke callbacks for real requests only and except requests made with Patron client

        WebMock.after_request(:except => [:patron], :real_requests_only => true)  do |request_signature, response|
            puts "Request #{request_signature} was made and #{response} was returned"
        end

* `to_raise()` now accepts an exception instance or a string as argument in addition to an exception class

        stub_request(:any, 'www.example.net').to_raise(StandardError.new("some error"))

        stub_request(:any, 'www.example.net').to_raise("some error")

* Matching requests based on a URI is 30% faster

* Fixed constant namespace issues in HTTPClient adapter. Thanks to Nathaniel Bibler for submitting a patch.

## 1.2.2

* Fixed problem where ArgumentError was raised if query params were made up of an array e.g. data[]=a&data[]=b. Thanks to Steve Tooke

## 1.2.1

* Changed license from GPL to MIT

* Fixed gemspec file. Thanks to Razic

## 1.2.0

* RSpec 2 compatibility. Thanks to Sam Phillips!

* :allow_localhost => true' now permits 127.0.0.1 as well as 'localhost'. Thanks to Mack Earnhardt

* Request URI matching in now 2x faster!


## 1.1.0

* [VCR](http://github.com/myronmarston/vcr/) compatibility. Many thanks to Myron Marston for all suggestions.

* Support for stubbing requests and returning responses with multiple headers with the same name. i.e multiple Accept headers.

                stub_http_request(:get, 'www.example.com').
                  with(:headers => {'Accept' => ['image/png', 'image/jpeg']}).
                  to_return(:body => 'abc')
                RestClient.get('www.example.com',
                 {"Accept" => ['image/png', 'image/jpeg']}) # ===> "abc\n"

* When real net connections are disabled and unstubbed request is made, WebMock throws WebMock::NetConnectNotAllowedError instead of assertion error or StandardError.

* Added WebMock.version()


## 1.0.0

* Added support for [Patron](http://toland.github.com/patron/)

* Responses dynamically evaluated from block (idea and implementation by Tom Ward)

                stub_request(:any, 'www.example.net').
                     to_return { |request| {:body => request.body} }

                RestClient.post('www.example.net', 'abc')    # ===> "abc\n"

* Responses dynamically evaluated from lambda (idea and implementation by Tom Ward)

        stub_request(:any, 'www.example.net').
              to_return(lambda { |request| {:body => request.body} })

            RestClient.post('www.example.net', 'abc')    # ===> "abc\n"

* Response with custom status message

                stub_request(:any, "www.example.com").to_return(:status => [500, "Internal Server Error"])

                req = Net::HTTP::Get.new("/")
                Net::HTTP.start("www.example.com") { |http| http.request(req) }.message # ===> "Internal Server Error"

* Raising timeout errors (suggested by Jeffrey Jones) (compatibility with Ruby 1.8.6 by Mack Earnhardt)

                stub_request(:any, 'www.example.net').to_timeout

                RestClient.post('www.example.net', 'abc')    # ===> RestClient::RequestTimeout

* External requests can be disabled while allowing localhost (idea and implementation by Mack Earnhardt)

                WebMock.disable_net_connect!(:allow_localhost => true)

                Net::HTTP.get('www.something.com', '/')   # ===> Failure

                Net::HTTP.get('localhost:9887', '/')      # ===> Allowed. Perhaps to Selenium?


### Bug fixes

* Fixed issue where Net::HTTP adapter didn't work for requests with body responding to read (reported by Tekin Suleyman)
* Fixed issue where request stub with headers declared as nil was matching requests with non empty headers

## 0.9.1

* Fixed issue where response status code was not read from raw (curl -is) responses

## 0.9.0

* Matching requests against provided block (by Sergio Gil)

                stub_request(:post, "www.example.com").with { |request| request.body == "abc" }.to_return(:body => "def")
                RestClient.post('www.example.com', 'abc')    # ===> "def\n"
                request(:post, "www.example.com").with { |req| req.body == "abc" }.should have_been_made
                #or
                assert_requested(:post, "www.example.com") { |req| req.body == "abc" }

* Matching request body against regular expressions (suggested by Ben Pickles)

                stub_request(:post, "www.example.com").with(:body => /^.*world$/).to_return(:body => "abc")
                RestClient.post('www.example.com', 'hello world')    # ===> "abc\n"

* Matching request headers against regular expressions (suggested by Ben Pickles)

                stub_request(:post, "www.example.com").with(:headers => {"Content-Type" => /image\/.+/}).to_return(:body => "abc")
                RestClient.post('www.example.com', '', {'Content-Type' => 'image/png'})    # ===> "abc\n"

* Replaying raw responses recorded with `curl -is`

                `curl -is www.example.com > /tmp/example_curl_-is_output.txt`
                raw_response_file = File.new("/tmp/example_curl_-is_output.txt")

        from file

                stub_request(:get, "www.example.com").to_return(raw_response_file)

        or string

                stub_request(:get, "www.example.com").to_return(raw_response_file.read)

* Multiple responses for repeated requests

                stub_request(:get, "www.example.com").to_return({:body => "abc"}, {:body => "def"})
                Net::HTTP.get('www.example.com', '/')    # ===> "abc\n"
                Net::HTTP.get('www.example.com', '/')    # ===> "def\n"

* Multiple responses using chained `to_return()` or `to_raise()` declarations

                stub_request(:get, "www.example.com").
                        to_return({:body => "abc"}).then.  #then() just is a syntactic sugar
                        to_return({:body => "def"}).then.
                        to_raise(MyException)
                Net::HTTP.get('www.example.com', '/')    # ===> "abc\n"
                Net::HTTP.get('www.example.com', '/')    # ===> "def\n"
                Net::HTTP.get('www.example.com', '/')    # ===> MyException raised

* Specifying number of times given response should be returned

                stub_request(:get, "www.example.com").
                        to_return({:body => "abc"}).times(2).then.
                        to_return({:body => "def"})

                Net::HTTP.get('www.example.com', '/')    # ===> "abc\n"
                Net::HTTP.get('www.example.com', '/')    # ===> "abc\n"
                Net::HTTP.get('www.example.com', '/')    # ===> "def\n"

* Added support for `Net::HTTP::Post#body_stream`

        This fixes compatibility with new versions of RestClient

* WebMock doesn't suppress default request headers added by http clients anymore.

        i.e. Net::HTTP adds `'Accept'=>'*/*'` to all requests by default



## 0.8.2

  * Fixed issue where WebMock was not closing IO object passed as response body after reading it.
  * Ruby 1.9.2 compat: Use `File#expand_path` for require path because "." is not be included in LOAD_PATH since Ruby 1.9.2


## 0.8.1

  * Fixed HTTPClient adapter compatibility with Ruby 1.8.6 (reported by Piotr Usewicz)
  * Net:HTTP adapter now handles request body assigned as Net::HTTP::Post#body attribute (fixed by Mack Earnhardt)
  * Fixed issue where requests were not matching stubs with Accept header set.(reported by Piotr Usewicz)
  * Fixed compatibility with Ruby 1.9.1, 1.9.2 and JRuby 1.3.1 (reported by Diego E. “Flameeyes” Pettenò)
  * Fixed issue with response body declared as IO object and multiple requests (reported by Niels Meersschaert)
  * Fixed "undefined method `assertion_failure'" error (reported by Nick Plante)


## 0.8.0

  * Support for HTTPClient (sync and async requests)
  * Support for dynamic responses. Response body and headers can be now declared as lambda.
        (Thanks to Ivan Vega ( @ivanyv ) for suggesting this feature)
  * Support for stubbing and expecting requests with empty body
  * Executing non-stubbed request leads to failed expectation instead of error


### Bug fixes

  * Basic authentication now works correctly
  * Fixed problem where WebMock didn't call a block with the response when block was provided
  * Fixed problem where uris with single slash were not matching uris without path provided


## 0.7.3

  * Clarified documentation
  * Fixed some issues with loading of Webmock classes
  * Test::Unit and RSpec adapters have to be required separately


## 0.7.2

  * Added support for matching escaped and non escaped URLs
