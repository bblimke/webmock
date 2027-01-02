require 'spec_helper'

describe WebMock::RequestPattern do

  describe "describing itself" do
    it "should report string describing itself" do
      expect(WebMock::RequestPattern.new(:get, "www.example.com",
      body: "abc", headers: {'A' => 'a', 'B' => 'b'}).to_s).to eq(
        "GET http://www.example.com/ with body \"abc\" with headers {'A'=>'a', 'B'=>'b'}"
      )
    end

    it "should report string describing itself with block" do
      expect(WebMock::RequestPattern.new(:get, "www.example.com",
      body: "abc", headers: {'A' => 'a', 'B' => 'b'}).with {|req| true}.to_s).to eq(
        "GET http://www.example.com/ with body \"abc\" with headers {'A'=>'a', 'B'=>'b'} with given block"
      )
    end

    it "should report string describing itself with query params" do
      expect(WebMock::RequestPattern.new(:get, /.*example.*/, query: {'a' => ['b', 'c']}).to_s).to eq(
        "GET /.*example.*/ with query params #{{"a" => ["b", "c"]}}"
      )
    end

    it "should report string describing itself with query params as hash including matcher" do
      expect(WebMock::RequestPattern.new(:get, /.*example.*/,
      query: WebMock::Matchers::HashIncludingMatcher.new({'a' => ['b', 'c']})).to_s).to eq(
        "GET /.*example.*/ with query params hash_including(#{{"a" => ["b", "c"]}})"
      )
    end

    it "should report string describing itself with any query params" do
      expect(WebMock::RequestPattern.new(:get, "www.example.com", query: :any).to_s).to eq(
        "GET http://www.example.com/ with query params anything"
      )
    end

    it "should report string describing itself with query params as an empty hash including matcher" do
      expect(WebMock::RequestPattern.new(:get, "www.example.com",
      query: WebMock::Matchers::HashIncludingMatcher.new({})).to_s).to eq(
        "GET http://www.example.com/ with query params hash_including({})"
      )
    end

    it "should report string describing itself with body as hash including matcher" do
      expect(WebMock::RequestPattern.new(:get, /.*example.*/,
      body: WebMock::Matchers::HashIncludingMatcher.new({'a' => ['b', 'c']})).to_s).to eq(
        "GET /.*example.*/ with body hash_including(#{{"a" => ["b", "c"]}})"
      )
    end

    it "should report string describing itself with proxy" do
      expect(WebMock::RequestPattern.new(:get, "www.example.com",
      proxy: {"host" => "proxy.example.com", "port" => 8080}).to_s).to eq(
        "GET http://www.example.com/ with proxy #{{"host" => "proxy.example.com", "port" => 8080}.inspect}"
      )
    end
  end

  describe "with" do
    before(:each) do
      @request_pattern =WebMock::RequestPattern.new(:get, "www.example.com")
    end

    it "should have assigned body pattern" do
      @request_pattern.with(body: "abc")
      expect(@request_pattern.to_s).to eq(WebMock::RequestPattern.new(:get, "www.example.com", body: "abc").to_s)
    end

    it "should have assigned normalized headers pattern" do
      @request_pattern.with(headers: {'A' => 'a'})
      expect(@request_pattern.to_s).to eq(WebMock::RequestPattern.new(:get, "www.example.com", headers: {'A' => 'a'}).to_s)
    end

    it "should have assigned proxy pattern" do
      @request_pattern.with(proxy: {"host" => "proxy.example.com", "port" => 8080})
      expect(@request_pattern.to_s).to eq(WebMock::RequestPattern.new(:get, "www.example.com", proxy: {"host" => "proxy.example.com", "port" => 8080}).to_s)
    end

    it "should raise an error if options passed to `with` are invalid" do
      expect { @request_pattern.with(foo: "bar") }.to raise_error('Unknown key: "foo". Valid keys are: "body", "headers", "query", "basic_auth", "proxy"')
    end

    it "should raise an error if neither options or block is provided" do
      expect { @request_pattern.with() }.to raise_error('#with method invoked with no arguments. Either options hash or block must be specified. Created a block with do..end? Try creating it with curly braces {} instead.')
    end
  end


  class WebMock::RequestPattern
    def match(request_signature)
      self.matches?(request_signature)
    end
  end

  describe "with called again with options only" do
    it "should keep the block given earlier" do
      pattern = WebMock::RequestPattern.new(:post, "www.example.com").with { |request| request.body == "abc" }
      pattern.with(headers: {"A" => "a"})
      expect(pattern).not_to match(WebMock::RequestSignature.new(:post, "www.example.com", body: "xyz", headers: {"A" => "a"}))
      expect(pattern).to match(WebMock::RequestSignature.new(:post, "www.example.com", body: "abc", headers: {"A" => "a"}))
    end
  end

  describe "when matching" do

    it "should match if uri matches and method matches" do
      expect(WebMock::RequestPattern.new(:get, "www.example.com")).
        to match(WebMock::RequestSignature.new(:get, "www.example.com"))
    end

    it "should match if uri matches and method pattern is any" do
      expect(WebMock::RequestPattern.new(:any, "www.example.com")).
        to match(WebMock::RequestSignature.new(:get, "www.example.com"))
    end

    it "should not match if request has different method" do
      expect(WebMock::RequestPattern.new(:post, "www.example.com")).
        not_to match(WebMock::RequestSignature.new(:get, "www.example.com"))
    end

    it "should match if uri matches request uri" do
      expect(WebMock::RequestPattern.new(:get, "www.example.com")).
        to match(WebMock::RequestSignature.new(:get, "www.example.com"))
    end

    ["get", "GET", :GET, "any", "ANY"].each do |method|
      it "should match if method is given as #{method.inspect}" do
        expect(WebMock::RequestPattern.new(method, "www.example.com")).
          to match(WebMock::RequestSignature.new(:get, "www.example.com"))
      end
    end

    it "should not match if method given as a string is different" do
      expect(WebMock::RequestPattern.new("post", "www.example.com")).
        not_to match(WebMock::RequestSignature.new(:get, "www.example.com"))
    end

    it "should match a request made with an upper case method" do
      expect(WebMock::RequestPattern.new(:get, "www.example.com")).
        to match(WebMock::RequestSignature.new("GET", "www.example.com"))
    end

    it "should not match any request, and not raise, if method is nil" do
      expect(WebMock::RequestPattern.new(nil, "www.example.com")).
        not_to match(WebMock::RequestSignature.new(:get, "www.example.com"))
    end

    it "should match if request has unescaped uri" do
      expect(WebMock::RequestPattern.new(:get, "www.example.com/my%20path")).
        to match(WebMock::RequestSignature.new(:get, "www.example.com/my path"))
    end

    it "should match if request has escaped uri" do
      expect(WebMock::RequestPattern.new(:get, "www.example.com/my path")).
        to match(WebMock::RequestSignature.new(:get, "www.example.com/my%20path"))
    end

    it "should match if uri regexp pattern matches unescaped form of request uri" do
      expect(WebMock::RequestPattern.new(:get, /.*my path.*/)).
        to match(WebMock::RequestSignature.new(:get, "www.example.com/my%20path"))
    end

    it "should match if uri regexp pattern matches request uri" do
      expect(WebMock::RequestPattern.new(:get, /.*example.*/)).
        to match(WebMock::RequestSignature.new(:get, "www.example.com"))
    end

    it "should match if uri matches requesst uri as URI object" do
      expect(WebMock::RequestPattern.new(:get, URI.parse("www.example.com"))).
        to match(WebMock::RequestSignature.new(:get, "www.example.com"))
    end

    it "should match if uri proc pattern returning true" do
      expect(WebMock::RequestPattern.new(:get, ->(uri) { true })).
        to match(WebMock::RequestSignature.new(:get, "www.example.com"))
    end

    it "should not match if uri proc pattern returns false" do
      expect(WebMock::RequestPattern.new(:get, ->(uri) { false })).
        not_to match(WebMock::RequestSignature.new(:get, "www.example.com"))
    end

    it "should match if uri Addressable::Template pattern matches unescaped form of request uri" do
      expect(WebMock::RequestPattern.new(:get, Addressable::Template.new("www.example.com/{any_path}"))).
        to match(WebMock::RequestSignature.new(:get, "www.example.com/my%20path"))
    end

    it "should match if uri Addressable::Template pattern matches request uri" do
      expect(WebMock::RequestPattern.new(:get, Addressable::Template.new("www.example.com"))).
        to match(WebMock::RequestSignature.new(:get, "www.example.com"))
    end

    it "should match if Addressable::Template pattern has a literal fragment and request uri has the same fragment" do
      expect(WebMock::RequestPattern.new(:get, Addressable::Template.new("http://example.com/{id}#section"))).
        to match(WebMock::RequestSignature.new(:get, "http://example.com/123#section"))
    end

    it "should match if Addressable::Template pattern has a literal fragment and request uri has no fragment" do
      expect(WebMock::RequestPattern.new(:get, Addressable::Template.new("http://example.com/{id}#section"))).
        to match(WebMock::RequestSignature.new(:get, "http://example.com/123"))
    end

    it "should match if Addressable::Template pattern has a fragment expression and request uri has no fragment" do
      expect(WebMock::RequestPattern.new(:get, Addressable::Template.new("http://example.com/{id}{#fragment}"))).
        to match(WebMock::RequestSignature.new(:get, "http://example.com/123"))
    end

    it "should preserve an encoded %23 in the path and query of an Addressable::Template pattern" do
      expect(WebMock::RequestPattern.new(:get, Addressable::Template.new("http://example.com/a%23b?q=c%23d"))).
        to match(WebMock::RequestSignature.new(:get, "http://example.com/a%23b?q=c%23d"))
      expect(WebMock::RequestPattern.new(:get, Addressable::Template.new("http://example.com/a%23b"))).
        not_to match(WebMock::RequestSignature.new(:get, "http://example.com/a"))
    end

    it "should match if uri Addressable::Template pattern matches request uri without TLD" do
      expect(WebMock::RequestPattern.new(:get, Addressable::Template.new("localhost"))).
        to match(WebMock::RequestSignature.new(:get, "localhost"))
    end

    it "should match if Addressable::Template pattern that has ip address host matches request uri" do
      signature = WebMock::RequestSignature.new(:get, "127.0.0.1:3000/1234")
      uri = Addressable::Template.new("127.0.0.1:3000/{id}")
      expect(WebMock::RequestPattern.new(:get, uri)).to match(signature)
    end

    it "should match if Addressable::Template pattern that has ip address host without port matches request uri" do
      signature = WebMock::RequestSignature.new(:get, "127.0.0.1/1234")
      uri = Addressable::Template.new("127.0.0.1/{id}")
      expect(WebMock::RequestPattern.new(:get, uri)).to match(signature)
    end

    it "should match if Addressable::Template pattern host matches request uri" do
      signature = WebMock::RequestSignature.new(:get, "www.example.com")
      uri = Addressable::Template.new("{subdomain}.example.com")
      expect(WebMock::RequestPattern.new(:get, uri)).to match(signature)
    end

    it "should not match if Addressable::Template pattern host does not match request uri" do
      signature = WebMock::RequestSignature.new(:get, "www.bad-example.com")
      uri = Addressable::Template.new("{subdomain}.example.com")
      expect(WebMock::RequestPattern.new(:get, uri)).not_to match(signature)
    end

    it "should match if uri Addressable::Template pattern matches request uri without a schema and a path " do
      signature = WebMock::RequestSignature.new(:get, "127.0.0.1:3000")
      uri = Addressable::Template.new("127.0.0.1:3000")
      expect(WebMock::RequestPattern.new(:get, uri)).to match(signature)
    end

    it "should match for uris with same parameters as pattern" do
      expect(WebMock::RequestPattern.new(:get, "www.example.com?a=1&b=2")).
        to match(WebMock::RequestSignature.new(:get, "www.example.com?a=1&b=2"))
    end

    it "should not match for uris with different parameters" do
      expect(WebMock::RequestPattern.new(:get, "www.example.com?a=1&b=2")).
        not_to match(WebMock::RequestSignature.new(:get, "www.example.com?a=2&b=1"))
    end

    it "should match if uri pattern has an uppercase scheme" do
      expect(WebMock::RequestPattern.new(:get, "HTTP://www.example.com/a")).
        to match(WebMock::RequestSignature.new(:get, "http://www.example.com/a"))
      expect(WebMock::RequestPattern.new(:get, "HTTPS://www.example.com/a")).
        to match(WebMock::RequestSignature.new(:get, "https://www.example.com/a"))
      expect(WebMock::RequestPattern.new(:get, "HTTPS://www.example.com/a")).
        not_to match(WebMock::RequestSignature.new(:get, "http://www.example.com/a"))
    end

    it "should match for uri parameters in different order" do
      expect(WebMock::RequestPattern.new(:get, "www.example.com?b=2&a=1")).
        to match(WebMock::RequestSignature.new(:get, "www.example.com?a=1&b=2"))
    end

    describe "when parameters are escaped" do

      it "should match if uri pattern has escaped parameters and request has unescaped parameters" do
        expect(WebMock::RequestPattern.new(:get, "www.example.com/?a=a%20b")).
          to match(WebMock::RequestSignature.new(:get, "www.example.com/?a=a b"))
      end

      it "should match if uri pattern has unescaped parameters and request has escaped parameters" do
        expect(WebMock::RequestPattern.new(:get, "www.example.com/?a=a b")).
          to match(WebMock::RequestSignature.new(:get, "www.example.com/?a=a%20b"))
      end

      it "should match if uri regexp pattern matches uri with unescaped parameters and request has escaped parameters" do
        expect(WebMock::RequestPattern.new(:get, /.*a=a b.*/)).
          to match(WebMock::RequestSignature.new(:get, "www.example.com/?a=a%20b"))
      end

      it "should match if uri regexp pattern matches uri with escaped parameters and request has unescaped parameters"  do
        expect(WebMock::RequestPattern.new(:get, /.*a=a%20b.*/)).
          to match(WebMock::RequestSignature.new(:get, "www.example.com/?a=a b"))
      end

      it "should match if uri Addressable::Template pattern matches uri without parameter value and request has escaped parameters" do
        expect(WebMock::RequestPattern.new(:get, Addressable::Template.new("www.example.com/{?a}"))).
          to match(WebMock::RequestSignature.new(:get, "www.example.com/?a=a%20b"))
      end

      it "should match if uri Addressable::Template pattern matches uri without parameter value and request has unescaped parameters"  do
        expect(WebMock::RequestPattern.new(:get, Addressable::Template.new("www.example.com/{?a}"))).
          to match(WebMock::RequestSignature.new(:get, "www.example.com/?a=a b"))
      end

      it "should match if uri Addressable::Template pattern matches uri with unescaped parameter value and request has unescaped parameters"  do
        expect(WebMock::RequestPattern.new(:get, Addressable::Template.new("www.example.com/?a=a b"))).
          to match(WebMock::RequestSignature.new(:get, "www.example.com/?a=a b"))
      end

      it "should match if uri Addressable::Template pattern matches uri with escaped parameter value and request has escaped parameters"  do
        expect(WebMock::RequestPattern.new(:get, Addressable::Template.new("www.example.com/?a=a%20b"))).
          to match(WebMock::RequestSignature.new(:get, "www.example.com/?a=a%20b"))
      end

    end

    describe "when matching requests on query params" do

      it "should not match a query that repeats a nested key under [] with other values" do
        pattern = WebMock::RequestPattern.new(:get, "www.example.com/?items[][address][city]=X&items[][address][city]=Y")
        expect(pattern).to match(WebMock::RequestSignature.new(:get, "www.example.com/?items[][address][city]=X&items[][address][city]=Y"))
        expect(pattern).not_to match(WebMock::RequestSignature.new(:get, "www.example.com/?items[][address][city]=Z&items[][address][city]=Y"))
      end

      it "should match an array of hashes regardless of the order of the query keys" do
        signature = WebMock::RequestSignature.new(:get, "www.example.com/?items[][id]=2&items[][id]=1&page=3&z=4")
        items = [{"id" => "2"}, {"id" => "1"}]
        expect(WebMock::RequestPattern.new(:get, "www.example.com", query: {"page" => "3", "items" => items, "z" => "4"})).to match(signature)
        expect(WebMock::RequestPattern.new(:get, "www.example.com/?z=4", query: {"items" => items, "page" => "3"})).to match(signature)
        expect(WebMock::RequestPattern.new(:get, "www.example.com", query: {"page" => "3", "items" => items.reverse, "z" => "4"})).not_to match(signature)
      end

      it "should match more than ten indexed hashes in index order" do
        query = (0..10).map { |i| "a[#{i}][b]=#{i}" }.join("&")
        pattern_query = {"a" => (0..10).map { |i| {"b" => i.to_s} }}
        signature = WebMock::RequestSignature.new(:get, "www.example.com?#{query}")
        expect(WebMock::RequestPattern.new(:get, "www.example.com", query: pattern_query)).to match(signature)
        expect(WebMock::RequestPattern.new(:get, /.*example.*/, query: pattern_query)).to match(signature)
      end

      describe "when uri is described as regexp" do
        it "should match request query params declared as :any" do
          expect(WebMock::RequestPattern.new(:get, /.*example.*/, query: :any)).
            to match(WebMock::RequestSignature.new(:get, "www.example.com?a[]=b&a[]=c"))
        end

        it "should match request query params" do
          expect(WebMock::RequestPattern.new(:get, /.*example.*/, query: {"a" => ["b", "c"]})).
            to match(WebMock::RequestSignature.new(:get, "www.example.com?a[]=b&a[]=c"))
        end

        it "should not match request query params if params don't match" do
          expect(WebMock::RequestPattern.new(:get, /.*example.*/, query: {"x" => ["b", "c"]})).
            not_to match(WebMock::RequestSignature.new(:get, "www.example.com?a[]=b&a[]=c"))
        end

        it "should match request query params with an array nested in an array of hashes" do
          expect(WebMock::RequestPattern.new(:get, /.*example.*/, query: {"a" => [{"b" => [{"c" => "1"}]}]})).
            to match(WebMock::RequestSignature.new(:get, "www.example.com?a[][b][][c]=1"))
        end

        it "should match when query params are declared as HashIncluding matcher matching params" do
          expect(WebMock::RequestPattern.new(:get, /.*example.*/,
          query: WebMock::Matchers::HashIncludingMatcher.new({"a" => ["b", "c"]}))).
            to match(WebMock::RequestSignature.new(:get, "www.example.com?a[]=b&a[]=c&b=1"))
        end

        it "should not match when query params are declared as HashIncluding matcher not matching params" do
          expect(WebMock::RequestPattern.new(:get, /.*example.*/,
          query: WebMock::Matchers::HashIncludingMatcher.new({"x" => ["b", "c"]}))).
            not_to match(WebMock::RequestSignature.new(:get, "www.example.com?a[]=b&a[]=c&b=1"))
        end

        it "should match when query params are declared as RSpec HashIncluding matcher matching params" do
          expect(WebMock::RequestPattern.new(:get, /.*example.*/,
          query: RSpec::Mocks::ArgumentMatchers::HashIncludingMatcher.new({"a" => ["b", "c"]}))).
            to match(WebMock::RequestSignature.new(:get, "www.example.com?a[]=b&a[]=c&b=1"))
        end

        it "should not match when query params are declared as RSpec HashIncluding matcher not matching params" do
          expect(WebMock::RequestPattern.new(:get, /.*example.*/,
          query: RSpec::Mocks::ArgumentMatchers::HashIncludingMatcher.new({"a" => ["b", "d"]}))).
            not_to match(WebMock::RequestSignature.new(:get, "www.example.com?a[]=b&a[]=c&b=1"))
        end

        it "should match when query params are declared as HashExcluding matcher matching params" do
          expect(WebMock::RequestPattern.new(:get, /.*example.*/,
          query: WebMock::Matchers::HashExcludingMatcher.new({"x" => ["b", "c"]}))).
            to match(WebMock::RequestSignature.new(:get, "www.example.com?a[]=b&a[]=c&b=1"))
        end

        it "should not match when query params are declared as HashExcluding matcher not matching params" do
          expect(WebMock::RequestPattern.new(:get, /.*example.*/,
          query: WebMock::Matchers::HashExcludingMatcher.new({"a" => ["b", "c"]}))).
            not_to match(WebMock::RequestSignature.new(:get, "www.example.com?a[]=b&a[]=c&b=1"))
        end

        it "should match when query params are declared as RSpec HashExcluding matcher matching params" do
          expect(WebMock::RequestPattern.new(:get, /.*example.*/,
          query: RSpec::Mocks::ArgumentMatchers::HashExcludingMatcher.new({"a" => ["b", "d"]}))).
            to match(WebMock::RequestSignature.new(:get, "www.example.com?a[]=b&a[]=c&b=1"))
        end

        it "should not match when query params are declared as RSpec HashExcluding matcher not matching params" do
          expect(WebMock::RequestPattern.new(:get, /.*example.*/,
          query: RSpec::Mocks::ArgumentMatchers::HashExcludingMatcher.new({"a" => ["b", "c"]}))).
            not_to match(WebMock::RequestSignature.new(:get, "www.example.com?a[]=b&a[]=c&b=1"))
        end

        it "should compare Integer and boolean query values as strings" do
          signature = WebMock::RequestSignature.new(:get, "www.example.com?a=1&b=true&c[]=2")
          expect(WebMock::RequestPattern.new(:get, /.*example.*/, query: {"a" => 1, "b" => true, "c" => [2]})).
            to match(signature)
          expect(WebMock::RequestPattern.new(:get, /.*example.*/, query: {"a" => 2, "b" => true, "c" => [2]})).
            not_to match(signature)
        end

        it "should compare Integer values in HashIncluding matchers as strings" do
          signature = WebMock::RequestSignature.new(:get, "www.example.com?a=1&b=2")
          expect(WebMock::RequestPattern.new(:get, /.*example.*/,
            query: WebMock::Matchers::HashIncludingMatcher.new({"a" => 1}))).to match(signature)
          expect(WebMock::RequestPattern.new(:get, /.*example.*/,
            query: RSpec::Mocks::ArgumentMatchers::HashIncludingMatcher.new({a: 1}))).to match(signature)
          expect(WebMock::RequestPattern.new(:get, /.*example.*/,
            query: WebMock::Matchers::HashIncludingMatcher.new({"a" => 2}))).not_to match(signature)
        end

        it "should compare Integer values in HashExcluding matchers as strings" do
          signature = WebMock::RequestSignature.new(:get, "www.example.com?a=1&b=2")
          expect(WebMock::RequestPattern.new(:get, /.*example.*/,
            query: WebMock::Matchers::HashExcludingMatcher.new({"a" => 1}))).not_to match(signature)
          expect(WebMock::RequestPattern.new(:get, /.*example.*/,
            query: RSpec::Mocks::ArgumentMatchers::HashExcludingMatcher.new({a: 1}))).not_to match(signature)
          expect(WebMock::RequestPattern.new(:get, /.*example.*/,
            query: WebMock::Matchers::HashExcludingMatcher.new({"a" => 2}))).to match(signature)
        end

        it "should compare Integer values in nested matchers as strings" do
          signature = WebMock::RequestSignature.new(:get, "www.example.com?filter[page]=2&x=1")
          [
            WebMock::Matchers::HashIncludingMatcher.new({filter: WebMock::Matchers::HashIncludingMatcher.new({page: 2})}),
            RSpec::Mocks::ArgumentMatchers::HashIncludingMatcher.new({filter: RSpec::Mocks::ArgumentMatchers::HashIncludingMatcher.new({page: 2})}),
            {"filter" => RSpec::Mocks::ArgumentMatchers::HashIncludingMatcher.new({page: 2}), "x" => 1}
          ].each do |query|
            expect(WebMock::RequestPattern.new(:get, /.*example.*/, query: query)).to match(signature)
          end
          expect(WebMock::RequestPattern.new(:get, /.*example.*/,
            query: {"filter" => RSpec::Mocks::ArgumentMatchers::HashExcludingMatcher.new({page: 2}), "x" => 1})).
            not_to match(signature)
        end

        it "should compare values in nested RSpec matchers the way RSpec does" do
          signature = WebMock::RequestSignature.new(:get, "www.example.com?filter[tags][]=ruby")
          including = RSpec::Mocks::ArgumentMatchers::HashIncludingMatcher.new({"tags" => [/^rub/]})
          excluding = RSpec::Mocks::ArgumentMatchers::HashExcludingMatcher.new({"tags" => [/^rub/]})
          [
            RSpec::Mocks::ArgumentMatchers::HashIncludingMatcher.new({"filter" => including}),
            {"filter" => including}
          ].each do |query|
            expect(WebMock::RequestPattern.new(:get, /.*example.*/, query: query)).to match(signature)
          end
          [
            RSpec::Mocks::ArgumentMatchers::HashIncludingMatcher.new({"filter" => excluding}),
            {"filter" => excluding}
          ].each do |query|
            expect(WebMock::RequestPattern.new(:get, /.*example.*/, query: query)).not_to match(signature)
          end
        end

        it "should keep matchers given as query values in HashIncluding matchers" do
          expect(WebMock::RequestPattern.new(:get, /.*example.*/,
            query: WebMock::Matchers::HashIncludingMatcher.new({"a" => /\A\d\z/}))).
            to match(WebMock::RequestSignature.new(:get, "www.example.com?a=1"))
        end
      end

      describe "when uri is described as URI" do
        it "should match request query params" do
          expect(WebMock::RequestPattern.new(:get, URI.parse("www.example.com"), query: {"a" => ["b", "c"]})).
            to match(WebMock::RequestSignature.new(:get, "www.example.com?a[]=b&a[]=c"))
        end

        it "should not match request query params if params don't match" do
          expect(WebMock::RequestPattern.new(:get, URI.parse("www.example.com"), query: {"x" => ["b", "c"]})).
            not_to match(WebMock::RequestSignature.new(:get, "www.example.com?a[]=b&a[]=c"))
        end

        it "should match when query params are declared as HashIncluding matcher matching params" do
          expect(WebMock::RequestPattern.new(:get, URI.parse("www.example.com"),
          query: WebMock::Matchers::HashIncludingMatcher.new({"a" => ["b", "c"]}))).
            to match(WebMock::RequestSignature.new(:get, "www.example.com?a[]=b&a[]=c&b=1"))
        end

        it "should not match when query params are declared as HashIncluding matcher not matching params" do
          expect(WebMock::RequestPattern.new(:get, URI.parse("www.example.com"),
          query: WebMock::Matchers::HashIncludingMatcher.new({"x" => ["b", "c"]}))).
            not_to match(WebMock::RequestSignature.new(:get, "www.example.com?a[]=b&a[]=c&b=1"))
        end

        it "should match when query params are declared as RSpec HashIncluding matcher matching params" do
          expect(WebMock::RequestPattern.new(:get, URI.parse("www.example.com"),
          query: RSpec::Mocks::ArgumentMatchers::HashIncludingMatcher.new({"a" => ["b", "c"]}))).
            to match(WebMock::RequestSignature.new(:get, "www.example.com?a[]=b&a[]=c&b=1"))
        end

        it "should not match when query params are declared as RSpec HashIncluding matcher not matching params" do
          expect(WebMock::RequestPattern.new(:get, URI.parse("www.example.com"),
          query: RSpec::Mocks::ArgumentMatchers::HashIncludingMatcher.new({"a" => ["b", "d"]}))).
            not_to match(WebMock::RequestSignature.new(:get, "www.example.com?a[]=b&a[]=c&b=1"))
        end

        it "should match when query params are declared as HashExcluding matcher matching params" do
          expect(WebMock::RequestPattern.new(:get, URI.parse("www.example.com"),
          query: WebMock::Matchers::HashExcludingMatcher.new({"x" => ["b", "c"]}))).
            to match(WebMock::RequestSignature.new(:get, "www.example.com?a[]=b&a[]=c&b=1"))
        end

        it "should not match when query params are declared as HashExcluding matcher not matching params" do
          expect(WebMock::RequestPattern.new(:get, URI.parse("www.example.com"),
          query: WebMock::Matchers::HashExcludingMatcher.new({"a" => ["b", "c"]}))).
            not_to match(WebMock::RequestSignature.new(:get, "www.example.com?a[]=b&a[]=c&b=1"))
        end

        it "should match when query params are declared as RSpec HashExcluding matcher matching params" do
          expect(WebMock::RequestPattern.new(:get, URI.parse("www.example.com"),
          query: RSpec::Mocks::ArgumentMatchers::HashExcludingMatcher.new({"a" => ["b", "d"]}))).
            to match(WebMock::RequestSignature.new(:get, "www.example.com?a[]=b&a[]=c&b=1"))
        end

        it "should not match when query params are declared as RSpec HashExcluding matcher not matching params" do
          expect(WebMock::RequestPattern.new(:get, URI.parse("www.example.com"),
          query: RSpec::Mocks::ArgumentMatchers::HashExcludingMatcher.new({"a" => ["b", "c"]}))).
            not_to match(WebMock::RequestSignature.new(:get, "www.example.com?a[]=b&a[]=c&b=1"))
        end
      end

      describe "when uri is described as a proc" do
        it "should match request query params" do
          expect(WebMock::RequestPattern.new(:get, ->(uri) { true }, query: {"a" => ["b", "c"]})).
            to match(WebMock::RequestSignature.new(:get, "www.example.com?a[]=b&a[]=c"))
        end

        it "should not match request query params if params don't match" do
          expect(WebMock::RequestPattern.new(:get, ->(uri) { true }, query: {"x" => ["b", "c"]})).
            not_to match(WebMock::RequestSignature.new(:get, "www.example.com?a[]=b&a[]=c"))
        end

        it "should match when query params are declared as HashIncluding matcher matching params" do
          expect(WebMock::RequestPattern.new(:get, ->(uri) { true },
          query: WebMock::Matchers::HashIncludingMatcher.new({"a" => ["b", "c"]}))).
            to match(WebMock::RequestSignature.new(:get, "www.example.com?a[]=b&a[]=c&b=1"))
        end

        it "should not match when query params are declared as HashIncluding matcher not matching params" do
          expect(WebMock::RequestPattern.new(:get, ->(uri) { true },
          query: WebMock::Matchers::HashIncludingMatcher.new({"x" => ["b", "c"]}))).
            not_to match(WebMock::RequestSignature.new(:get, "www.example.com?a[]=b&a[]=c&b=1"))
        end

        it "should match when query params are declared as RSpec HashIncluding matcher matching params" do
          expect(WebMock::RequestPattern.new(:get, ->(uri) { true },
          query: RSpec::Mocks::ArgumentMatchers::HashIncludingMatcher.new({"a" => ["b", "c"]}))).
            to match(WebMock::RequestSignature.new(:get, "www.example.com?a[]=b&a[]=c&b=1"))
        end

        it "should not match when query params are declared as RSpec HashIncluding matcher not matching params" do
          expect(WebMock::RequestPattern.new(:get, ->(uri) { true },
          query: RSpec::Mocks::ArgumentMatchers::HashIncludingMatcher.new({"a" => ["b", "d"]}))).
            not_to match(WebMock::RequestSignature.new(:get, "www.example.com?a[]=b&a[]=c&b=1"))
        end

        it "should match when query params are declared as HashExcluding matcher matching params" do
          expect(WebMock::RequestPattern.new(:get, ->(uri) { true },
          query: WebMock::Matchers::HashExcludingMatcher.new({"x" => ["b", "c"]}))).
            to match(WebMock::RequestSignature.new(:get, "www.example.com?a[]=b&a[]=c&b=1"))
        end

        it "should not match when query params are declared as HashExcluding matcher not matching params" do
          expect(WebMock::RequestPattern.new(:get, ->(uri) { true },
          query: WebMock::Matchers::HashExcludingMatcher.new({"a" => ["b", "c"]}))).
            not_to match(WebMock::RequestSignature.new(:get, "www.example.com?a[]=b&a[]=c&b=1"))
        end

        it "should match when query params are declared as RSpec HashExcluding matcher matching params" do
          expect(WebMock::RequestPattern.new(:get, ->(uri) { true },
          query: RSpec::Mocks::ArgumentMatchers::HashExcludingMatcher.new({"a" => ["b", "d"]}))).
            to match(WebMock::RequestSignature.new(:get, "www.example.com?a[]=b&a[]=c&b=1"))
        end

        it "should not match when query params are declared as RSpec HashExcluding matcher not matching params" do
          expect(WebMock::RequestPattern.new(:get, ->(uri) { true },
          query: RSpec::Mocks::ArgumentMatchers::HashExcludingMatcher.new({"a" => ["b", "c"]}))).
            not_to match(WebMock::RequestSignature.new(:get, "www.example.com?a[]=b&a[]=c&b=1"))
        end
      end

      describe "when uri is described as Addressable::Template" do
        it "should match any query params declared as :any when the template has a query expansion" do
          expect(WebMock::RequestPattern.new(:get, Addressable::Template.new("www.example.com/thing{?x,y}"), query: :any)).
            to match(WebMock::RequestSignature.new(:get, "www.example.com/thing?z=1"))
        end

        it "should match a query expansion whose value has an encoded reserved character" do
          pattern = WebMock::RequestPattern.new(:get, Addressable::Template.new("https://example.com/test{?q}"))
          ["env%3Aproduction", "a%2Fb", "user%40example.com"].each do |value|
            expect(pattern).to match(WebMock::RequestSignature.new(:get, "https://example.com/test?q=#{value}"))
          end
          expect(pattern).not_to match(WebMock::RequestSignature.new(:get, "https://example.com/other?q=env%3Aproduction"))
        end

        it "should match a query expansion whose value has an encoded =" do
          expect(WebMock::RequestPattern.new(:get, Addressable::Template.new("https://example.com/test{?q}"))).
            to match(WebMock::RequestSignature.new(:get, "https://example.com/test?q=b%3Dc"))
        end

        it "should not match a request whose path has an encoded ?" do
          expect(WebMock::RequestPattern.new(:get, Addressable::Template.new("https://example.com/a{?q}"))).
            not_to match(WebMock::RequestSignature.new(:get, "https://example.com/a%3Fb?q=x:y"))
        end

        it "should not match a request whose path has an encoded /" do
          expect(WebMock::RequestPattern.new(:get, Addressable::Template.new("https://example.com/a/b{?q}"))).
            not_to match(WebMock::RequestSignature.new(:get, "https://example.com/a%2Fb?q=x:y"))
          expect(WebMock::RequestPattern.new(:get, Addressable::Template.new("https://example.com/a/{part}{?q}"))).
            to match(WebMock::RequestSignature.new(:get, "https://example.com/a/a%2Fb?q=x:y"))
        end

        it "should match a query expansion against a literal reserved character in the query" do
          expect(WebMock::RequestPattern.new(:get, Addressable::Template.new("https://example.com/test{?q}"))).
            to match(WebMock::RequestSignature.new(:get, "https://example.com/test?q=env:production"))
        end

        it "should raise an ArgumentError when query params are declared as :any and the template has a literal query" do
          expect {
            WebMock::RequestPattern.new(:get, Addressable::Template.new("www.example.com/search?q={q}"), query: :any)
          }.to raise_error(ArgumentError, /query: :any can't be combined with a query in the URI/)
        end

        it "should raise error if query params are specified" do
          expect(WebMock::RequestPattern.new(:get, Addressable::Template.new("www.example.com"), query: {"a" => ["b", "c"]})).
            to match(WebMock::RequestSignature.new(:get, "www.example.com?a[]=b&a[]=c"))
        end

        it "should not match request query params if params don't match" do
          expect(WebMock::RequestPattern.new(:get, Addressable::Template.new("www.example.com"), query: {"x" => ["b", "c"]})).
            not_to match(WebMock::RequestSignature.new(:get, "www.example.com?a[]=b&a[]=c"))
        end

        it "should match when query params are declared as HashIncluding matcher matching params" do
          expect(WebMock::RequestPattern.new(:get, Addressable::Template.new("www.example.com"),
          query: WebMock::Matchers::HashIncludingMatcher.new({"a" => ["b", "c"]}))).
            to match(WebMock::RequestSignature.new(:get, "www.example.com?a[]=b&a[]=c&b=1"))
        end

        it "should not match when query params are declared as HashIncluding matcher not matching params" do
          expect(WebMock::RequestPattern.new(:get, Addressable::Template.new("www.example.com"),
          query: WebMock::Matchers::HashIncludingMatcher.new({"x" => ["b", "c"]}))).
            not_to match(WebMock::RequestSignature.new(:get, "www.example.com?a[]=b&a[]=c&b=1"))
        end

        it "should match when query params are declared as RSpec HashIncluding matcher matching params" do
          expect(WebMock::RequestPattern.new(:get, Addressable::Template.new("www.example.com"),
          query: RSpec::Mocks::ArgumentMatchers::HashIncludingMatcher.new({"a" => ["b", "c"]}))).
            to match(WebMock::RequestSignature.new(:get, "www.example.com?a[]=b&a[]=c&b=1"))
        end

        it "should not match when query params are declared as RSpec HashIncluding matcher not matching params" do
          expect(WebMock::RequestPattern.new(:get, Addressable::Template.new("www.example.com"),
          query: RSpec::Mocks::ArgumentMatchers::HashIncludingMatcher.new({"a" => ["b", "d"]}))).
            not_to match(WebMock::RequestSignature.new(:get, "www.example.com?a[]=b&a[]=c&b=1"))
        end

        it "should match when query params are declared as HashExcluding matcher matching params" do
          expect(WebMock::RequestPattern.new(:get, Addressable::Template.new("www.example.com"),
          query: WebMock::Matchers::HashExcludingMatcher.new({"x" => ["b", "c"]}))).
            to match(WebMock::RequestSignature.new(:get, "www.example.com?a[]=b&a[]=c&b=1"))
        end

        it "should not match when query params are declared as HashExcluding matcher not matching params" do
          expect(WebMock::RequestPattern.new(:get, Addressable::Template.new("www.example.com"),
          query: WebMock::Matchers::HashExcludingMatcher.new({"a" => ["b", "c"]}))).
            not_to match(WebMock::RequestSignature.new(:get, "www.example.com?a[]=b&a[]=c&b=1"))
        end

        it "should match when query params are declared as RSpec HashExcluding matcher matching params" do
          expect(WebMock::RequestPattern.new(:get, Addressable::Template.new("www.example.com"),
          query: RSpec::Mocks::ArgumentMatchers::HashExcludingMatcher.new({"a" => ["b", "d"]}))).
            to match(WebMock::RequestSignature.new(:get, "www.example.com?a[]=b&a[]=c&b=1"))
        end

        it "should not match when query params are declared as RSpec HashExcluding matcher not matching params" do
          expect(WebMock::RequestPattern.new(:get, Addressable::Template.new("www.example.com"),
          query: RSpec::Mocks::ArgumentMatchers::HashExcludingMatcher.new({"a" => ["b", "c"]}))).
            not_to match(WebMock::RequestSignature.new(:get, "www.example.com?a[]=b&a[]=c&b=1"))
        end
      end

      describe "when uri is described as Addressable::URI" do
        it "should match request query params" do
          expect(WebMock::RequestPattern.new(:get, Addressable::URI.parse("www.example.com"), query: {"a" => ["b", "c"]})).
            to match(WebMock::RequestSignature.new(:get, "www.example.com?a[]=b&a[]=c"))
        end

        it "should not match request query params if params don't match" do
          expect(WebMock::RequestPattern.new(:get, Addressable::URI.parse("www.example.com"), query: {"x" => ["b", "c"]})).
            not_to match(WebMock::RequestSignature.new(:get, "www.example.com?a[]=b&a[]=c"))
        end

        it "should match when query params are declared as HashIncluding matcher matching params" do
          expect(WebMock::RequestPattern.new(:get, Addressable::URI.parse("www.example.com"),
          query: WebMock::Matchers::HashIncludingMatcher.new({"a" => ["b", "c"]}))).
            to match(WebMock::RequestSignature.new(:get, "www.example.com?a[]=b&a[]=c&b=1"))
        end

        it "should not match when query params are declared as HashIncluding matcher not matching params" do
          expect(WebMock::RequestPattern.new(:get, Addressable::URI.parse("www.example.com"),
          query: WebMock::Matchers::HashIncludingMatcher.new({"x" => ["b", "c"]}))).
            not_to match(WebMock::RequestSignature.new(:get, "www.example.com?a[]=b&a[]=c&b=1"))
        end

        it "should match when query params are declared as RSpec HashIncluding matcher matching params" do
          expect(WebMock::RequestPattern.new(:get, Addressable::URI.parse("www.example.com"),
          query: RSpec::Mocks::ArgumentMatchers::HashIncludingMatcher.new({"a" => ["b", "c"]}))).
            to match(WebMock::RequestSignature.new(:get, "www.example.com?a[]=b&a[]=c&b=1"))
        end

        it "should not match when query params are declared as RSpec HashIncluding matcher not matching params" do
          expect(WebMock::RequestPattern.new(:get, Addressable::URI.parse("www.example.com"),
          query: RSpec::Mocks::ArgumentMatchers::HashIncludingMatcher.new({"a" => ["b", "d"]}))).
            not_to match(WebMock::RequestSignature.new(:get, "www.example.com?a[]=b&a[]=c&b=1"))
        end

        it "should match when query params are declared as HashExcluding matcher matching params" do
          expect(WebMock::RequestPattern.new(:get, Addressable::URI.parse("www.example.com"),
          query: WebMock::Matchers::HashExcludingMatcher.new({"x" => ["b", "c"]}))).
            to match(WebMock::RequestSignature.new(:get, "www.example.com?a[]=b&a[]=c&b=1"))
        end

        it "should not match when query params are declared as HashExcluding matcher not matching params" do
          expect(WebMock::RequestPattern.new(:get, Addressable::URI.parse("www.example.com"),
          query: WebMock::Matchers::HashExcludingMatcher.new({"a" => ["b", "c"]}))).
            not_to match(WebMock::RequestSignature.new(:get, "www.example.com?a[]=b&a[]=c&b=1"))
        end

        it "should match when query params are declared as RSpec HashExcluding matcher matching params" do
          expect(WebMock::RequestPattern.new(:get, Addressable::URI.parse("www.example.com"),
          query: RSpec::Mocks::ArgumentMatchers::HashExcludingMatcher.new({"a" => ["b", "d"]}))).
            to match(WebMock::RequestSignature.new(:get, "www.example.com?a[]=b&a[]=c&b=1"))
        end

        it "should not match when query params are declared as RSpec HashExcluding matcher not matching params" do
          expect(WebMock::RequestPattern.new(:get, Addressable::URI.parse("www.example.com"),
          query: RSpec::Mocks::ArgumentMatchers::HashExcludingMatcher.new({"a" => ["b", "c"]}))).
            not_to match(WebMock::RequestSignature.new(:get, "www.example.com?a[]=b&a[]=c&b=1"))
        end
      end

      describe "when uri is described as string" do
        it "should match when query params are the same as declared in hash" do
          expect(WebMock::RequestPattern.new(:get, "www.example.com", query: {"a" => ["b", "c"]})).
            to match(WebMock::RequestSignature.new(:get, "www.example.com?a[]=b&a[]=c"))
        end

        it "should not match when query params are different than the declared in hash" do
          expect(WebMock::RequestPattern.new(:get, "www.example.com", query: {"a" => ["b", "c"]})).
            not_to match(WebMock::RequestSignature.new(:get, "www.example.com?x[]=b&a[]=c"))
        end

        it "should match when query params are the same as declared as string" do
          expect(WebMock::RequestPattern.new(:get, "www.example.com", query: "a[]=b&a[]=c")).
            to match(WebMock::RequestSignature.new(:get, "www.example.com?a[]=b&a[]=c"))
        end

        it "should match when query params are the same as declared both in query option or url" do
          expect(WebMock::RequestPattern.new(:get, "www.example.com/?x=3", query: "a[]=b&a[]=c")).
            to match(WebMock::RequestSignature.new(:get, "www.example.com/?x=3&a[]=b&a[]=c"))
        end

        it "should match a nested matcher in a query hash, with the query in the url too" do
          pattern = WebMock::RequestPattern.new(:get, "www.example.com/?a=1",
            query: {filter: RSpec::Mocks::ArgumentMatchers::HashIncludingMatcher.new({page: 2})})
          expect(pattern).to match(WebMock::RequestSignature.new(:get, "www.example.com/?a=1&filter[page]=2&filter[sort]=date"))
          expect(pattern).not_to match(WebMock::RequestSignature.new(:get, "www.example.com/?filter[page]=2"))
          expect(pattern.to_s).to start_with("GET http://www.example.com/ with query params")
        end

        it "should keep the url query and a nested matcher when query params are declared again" do
          pattern = WebMock::RequestPattern.new(:get, "www.example.com/?tenant=acme",
            query: {filter: RSpec::Mocks::ArgumentMatchers::HashIncludingMatcher.new({status: "open"})})
          pattern.with(query: {page: "2"})
          expect(pattern).to match(WebMock::RequestSignature.new(:get, "www.example.com/?tenant=acme&filter[status]=open&page=2"))
          expect(pattern).not_to match(WebMock::RequestSignature.new(:get, "www.example.com/?filter[status]=open&page=2"))
          expect(pattern).not_to match(WebMock::RequestSignature.new(:get, "www.example.com/?tenant=acme&page=2"))
          pattern.with(query: {filter: {status: "open"}})
          expect(pattern.to_s).to eq("GET http://www.example.com/?filter%5Bstatus%5D=open&page=2&tenant=acme")
        end

        it "should raise an ArgumentError when query params are declared as :any after a nested matcher" do
          pattern = WebMock::RequestPattern.new(:get, "www.example.com",
            query: {filter: RSpec::Mocks::ArgumentMatchers::HashIncludingMatcher.new({status: "open"})})
          expect { pattern.with(query: :any) }.to raise_error(ArgumentError, /query: :any can't be combined with a query in the URI/)
        end

        it "should keep query values that are neither numbers nor booleans as given" do
          case_insensitive = Class.new(String) { def ===(other) casecmp(other) == 0 end }
          proxy = Class.new(BasicObject) { def to_s; "OK" end }.new
          tenant_filter = Class.new(WebMock::Matchers::HashIncludingMatcher) do
            def initialize(key, value) super(key => value) end
          end
          expect(WebMock::RequestPattern.new(:get, "www.example.com",
            query: RSpec::Mocks::ArgumentMatchers::HashIncludingMatcher.new({key: case_insensitive.new("ok")}))).
            to match(WebMock::RequestSignature.new(:get, "www.example.com?key=OK"))
          expect(WebMock::RequestPattern.new(:get, "www.example.com", query: tenant_filter.new(:key, "OK"))).
            to match(WebMock::RequestSignature.new(:get, "www.example.com?key=OK"))
          expect(WebMock::RequestPattern.new(:get, "www.example.com", query: {key: [proxy]})).
            to match(WebMock::RequestSignature.new(:get, "www.example.com?key[]=OK"))
        end

        it "should match when query params are declared as HashIncluding matcher matching params" do
          expect(WebMock::RequestPattern.new(:get, "www.example.com",
          query: WebMock::Matchers::HashIncludingMatcher.new({"a" => ["b", "c"]}))).
            to match(WebMock::RequestSignature.new(:get, "www.example.com?a[]=b&a[]=c&b=1"))
        end

        it "should not match when query params are declared as HashIncluding matcher not matching params" do
          expect(WebMock::RequestPattern.new(:get, "www.example.com",
          query: WebMock::Matchers::HashIncludingMatcher.new({"x" => ["b", "c"]}))).
            not_to match(WebMock::RequestSignature.new(:get, "www.example.com?a[]=b&a[]=c&b=1"))
        end

        it "should match when query params are declared as RSpec HashIncluding matcher matching params" do
          expect(WebMock::RequestPattern.new(:get, "www.example.com",
          query: RSpec::Mocks::ArgumentMatchers::HashIncludingMatcher.new({"a" => ["b", "c"]}))).
            to match(WebMock::RequestSignature.new(:get, "www.example.com?a[]=b&a[]=c&b=1"))
        end

        it "should not match when query params are declared as RSpec HashIncluding matcher not matching params" do
          expect(WebMock::RequestPattern.new(:get, "www.example.com",
          query: RSpec::Mocks::ArgumentMatchers::HashIncludingMatcher.new({"a" => ["b", "d"]}))).
            not_to match(WebMock::RequestSignature.new(:get, "www.example.com?a[]=b&a[]=c&b=1"))
        end

        it "should match when query params are declared as HashExcluding matcher matching params" do
          expect(WebMock::RequestPattern.new(:get, "www.example.com",
          query: WebMock::Matchers::HashExcludingMatcher.new({"x" => ["b", "c"]}))).
            to match(WebMock::RequestSignature.new(:get, "www.example.com?a[]=b&a[]=c&b=1"))
        end

        it "should not match when query params are declared as HashExcluding matcher not matching params" do
          expect(WebMock::RequestPattern.new(:get, "www.example.com",
          query: WebMock::Matchers::HashExcludingMatcher.new({"a" => ["b", "c"]}))).
            not_to match(WebMock::RequestSignature.new(:get, "www.example.com?a[]=b&a[]=c&b=1"))
        end

        it "should match when query params are declared as RSpec HashExcluding matcher matching params" do
          expect(WebMock::RequestPattern.new(:get, "www.example.com",
          query: RSpec::Mocks::ArgumentMatchers::HashExcludingMatcher.new({"a" => ["b", "d"]}))).
            to match(WebMock::RequestSignature.new(:get, "www.example.com?a[]=b&a[]=c&b=1"))
        end

        it "should not match when query params are declared as RSpec HashExcluding matcher not matching params" do
          expect(WebMock::RequestPattern.new(:get, "www.example.com",
          query: RSpec::Mocks::ArgumentMatchers::HashExcludingMatcher.new({"a" => ["b", "c"]}))).
            not_to match(WebMock::RequestSignature.new(:get, "www.example.com?a[]=b&a[]=c&b=1"))
        end

        it "should not match when query params are declared as RSpec HashExcluding matcher with a key given without a value" do
          expect(WebMock::RequestPattern.new(:get, "www.example.com",
          query: RSpec::Mocks::ArgumentMatchers::HashExcludingMatcher.new({"b" => RSpec::Mocks::ArgumentMatchers::AnyArgMatcher::INSTANCE}))).
            not_to match(WebMock::RequestSignature.new(:get, "www.example.com?a[]=b&a[]=c&b=1"))
        end

        it "should not match when query params are declared as RSpec HashExcluding matcher with a regexp matching a param" do
          expect(WebMock::RequestPattern.new(:get, "www.example.com",
          query: RSpec::Mocks::ArgumentMatchers::HashExcludingMatcher.new({"b" => /\A\d\z/}))).
            not_to match(WebMock::RequestSignature.new(:get, "www.example.com?a[]=b&a[]=c&b=1"))
        end

        it "should match a request with any query params when query params are declared as :any" do
          expect(WebMock::RequestPattern.new(:get, "www.example.com", query: :any)).
            to match(WebMock::RequestSignature.new(:get, "www.example.com?a[]=b&a[]=c&b=1"))
        end

        it "should match a request without query params when query params are declared as :any" do
          expect(WebMock::RequestPattern.new(:get, "www.example.com", query: :any)).
            to match(WebMock::RequestSignature.new(:get, "www.example.com"))
        end

        it "should match a request without query params when query params are declared as HashExcluding matcher" do
          signature = WebMock::RequestSignature.new(:get, "www.example.com")
          ["www.example.com", /example/, Addressable::Template.new("www.example.com")].each do |uri|
            expect(WebMock::RequestPattern.new(:get, uri,
              query: WebMock::Matchers::HashExcludingMatcher.new({"a" => "b"}))).to match(signature)
            expect(WebMock::RequestPattern.new(:get, uri,
              query: RSpec::Mocks::ArgumentMatchers::HashExcludingMatcher.new({a: "b"}))).to match(signature)
          end
        end

        it "should not match a request without query params when query params are declared as HashIncluding matcher" do
          expect(WebMock::RequestPattern.new(:get, "www.example.com",
            query: WebMock::Matchers::HashIncludingMatcher.new({"a" => "b"}))).
            not_to match(WebMock::RequestSignature.new(:get, "www.example.com"))
        end

        it "should match when a query key has non ASCII characters" do
          signature = WebMock::RequestSignature.new(:get, "www.example.com/?pr%C3%A9nom=Zo%C3%A9&a=1")
          params = {"pr\u00e9nom" => "Zo\u00e9"}
          expect(WebMock::RequestPattern.new(:get, /example/, query: params.merge("a" => "1"))).to match(signature)
          expect(WebMock::RequestPattern.new(:get, "www.example.com",
            query: WebMock::Matchers::HashIncludingMatcher.new(params))).to match(signature)
          expect(WebMock::RequestPattern.new(:get, "www.example.com",
            query: WebMock::Matchers::HashExcludingMatcher.new(params))).not_to match(signature)
        end

        it "should not match a request to another path when query params are declared as :any" do
          expect(WebMock::RequestPattern.new(:get, "www.example.com/a", query: :any)).
            not_to match(WebMock::RequestSignature.new(:get, "www.example.com/b?x=1"))
        end

        it "should raise an ArgumentError when query params are declared as an unsupported value" do
          [:foo, 1, ["a=b"]].each do |query|
            expect {
              WebMock::RequestPattern.new(:get, "www.example.com", query: query)
            }.to raise_error(ArgumentError, "Query should be a String, Hash, :any, nil, or a hash_including or hash_excluding matcher. Got: #{query.class}")
          end
        end

        it "should match a request with any query params when query params are declared as an anything matcher" do
          [WebMock::Matchers::AnyArgMatcher.new(nil), RSpec::Mocks::ArgumentMatchers::AnyArgMatcher::INSTANCE].each do |matcher|
            pattern = WebMock::RequestPattern.new(:get, "www.example.com", query: matcher)
            expect(pattern).to match(WebMock::RequestSignature.new(:get, "www.example.com?a=1"))
            expect(pattern.to_s).to eq("GET http://www.example.com/ with query params anything")
          end
        end

        it "should raise an ArgumentError when query params are declared as :any for a uri with a query" do
          expect {
            WebMock::RequestPattern.new(:get, "www.example.com/?a=1", query: :any)
          }.to raise_error(ArgumentError, "query: :any can't be combined with a query in the URI http://www.example.com/?a=1, because no request would match. Remove the query from the URI.")
        end

        it "should raise an ArgumentError when query params are declared as :any after query params declared as hash" do
          expect {
            WebMock::RequestPattern.new(:get, "www.example.com", query: {"a" => "1"}).with(query: :any)
          }.to raise_error(ArgumentError, /query: :any can't be combined with a query in the URI/)
        end

        it "matches the order and count of repeated bare keys independently of other keys" do
          pattern = WebMock::RequestPattern.new(:get, /example/, query: "a=2&b=x&a=1&a=1")
          signature = ->(query) { WebMock::RequestSignature.new(:get, "www.example.com/?#{query}") }

          expect(pattern).to match(signature.call("a=2&a=1&a=1&b=x"))
          expect(pattern).not_to match(signature.call("a=1&a=1&a=2&b=x"))
          expect(pattern).not_to match(signature.call("a=2&a=1&b=x"))
          expect(pattern).not_to match(signature.call("a[]=2&a[]=1&a[]=1&b=x"))
        end

        it "distinguishes spaces from literal plus signs in nested names with hash_excluding" do
          pattern = WebMock::RequestPattern.new(:get, "www.example.com",
            query: hash_excluding("user" => {"first name" => "Sam"}))

          expect(pattern).not_to match(WebMock::RequestSignature.new(:get, "www.example.com/?user[first+name]=Sam"))
          expect(pattern).to match(WebMock::RequestSignature.new(:get, "www.example.com/?user[first%2Bname]=Sam"))
        end

        it "matches UTF-8 and binary parameter names in the same query" do
          request = WebMock::RequestSignature.new(:get, "www.example.com/?pr%C3%A9nom=Zo%C3%A9&%FF=1")
          pattern = WebMock::RequestPattern.new(:get, "www.example.com",
            query: hash_including("prénom" => "Zoé", "\xFF".b => "1"))
          expect(pattern).to match(request)
        end

        it "keeps binary and UTF-8 query fields under the same UTF-8 parent" do
          url = "www.example.com"
          request = WebMock::RequestSignature.new(:get, "#{url}/?%C3%A9[a]=1&%C3%A9[%FF]=2")
          fields = {"é" => {"a" => "1", "\xFF".b => "2"}}
          partial = {"é" => {"a" => "1"}}
          expect(WebMock::RequestPattern.new(:get, url, query: fields)).to match(request)
          expect(WebMock::RequestPattern.new(:get, url, query: hash_including(partial))).not_to match(request)
          expect(WebMock::RequestPattern.new(:get, url, query: hash_excluding(partial))).to match(request)
        end

        it "matches unrelated fields in a query with repeated keys" do
          request = WebMock::RequestSignature.new(:get, "www.example.com/?a=1&a=2&b=3")
          expect(WebMock::RequestPattern.new(:get, /example/, query: hash_including(b: "3"))).to match(request)
          expect(WebMock::RequestPattern.new(:get, /example/, query: hash_including(a: "2"))).not_to match(request)
          expect(WebMock::RequestPattern.new(:get, "www.example.com", query: {a: ["1", "2"], b: "3"})).not_to match(request)
        end

        it "should match a symbol value in hash_including" do
          request = WebMock::RequestSignature.new(:get, "www.example.com/?a=b&c=1")
          expect(WebMock::RequestPattern.new(:get, "www.example.com", query: WebMock::API.hash_including(a: :b))).to match(request)
          expect(WebMock::RequestPattern.new(:get, "www.example.com", query: WebMock::API.hash_including(a: :x))).not_to match(request)
        end

        it "excludes a scalar query value only when the whole parameter matches" do
          pattern = WebMock::RequestPattern.new(:get, /example/, query: hash_excluding(sort: "name"))
          expect(pattern).not_to match(WebMock::RequestSignature.new(:get, "www.example.com/?sort=name"))
          expect(pattern).to match(WebMock::RequestSignature.new(:get, "www.example.com/?sort=country&sort=name"))
        end

        context "with explicit indexes in the query" do
          let(:indexed) { WebMock::RequestSignature.new(:get, "www.example.com/?street[0]=foo&street[1]=bar") }

          it "matches bracketed hash keys against the indexed request" do
            pattern = WebMock::RequestPattern.new(:get, "www.example.com",
              query: {"street[0]" => "foo", "street[1]" => "bar"})
            expect(pattern).to match(indexed)
            reversed = WebMock::RequestSignature.new(:get, "www.example.com/?street[1]=bar&street[0]=foo")
            expect(pattern).to match(reversed)
            expect(WebMock::RequestPattern.new(:get, /example/,
              query: {"street[0]" => "foo", "street[1]" => "bar"})).to match(indexed)
          end

          it "matches an array against the indexed request, in index order" do
            expect(WebMock::RequestPattern.new(:get, "www.example.com",
              query: {street: ["foo", "bar"]})).to match(indexed)
            expect(WebMock::RequestPattern.new(:get, "www.example.com",
              query: {street: ["bar", "foo"]})).not_to match(indexed)
          end

          it "matches hash_including with a single bracketed key partially" do
            expect(WebMock::RequestPattern.new(:get, "www.example.com",
              query: hash_including("street[1]" => "bar"))).to match(indexed)
            expect(WebMock::RequestPattern.new(:get, "www.example.com",
              query: hash_including("street[1]" => "foo"))).not_to match(indexed)
            expect(WebMock::RequestPattern.new(:get, "www.example.com",
              query: hash_excluding("street[1]" => "bar"))).not_to match(indexed)
            expect(WebMock::RequestPattern.new(:get, "www.example.com",
              query: hash_excluding("street[2]" => "bar"))).to match(indexed)
          end

          it "only matches an explicit index against that index" do
            pattern = WebMock::RequestPattern.new(:get, "www.example.com", query: {"street[1]" => "bar"})
            expect(pattern).not_to match(WebMock::RequestSignature.new(:get, "www.example.com/?street[0]=bar"))
            expect(pattern).not_to match(WebMock::RequestSignature.new(:get, "www.example.com/?street[99]=bar"))
            expect(pattern).not_to match(indexed)
            expect(pattern).not_to match(WebMock::RequestSignature.new(:get, "www.example.com/?street[]=foo&street[]=bar"))
          end

          it "keeps the order of bracketless array values significant" do
            pattern = WebMock::RequestPattern.new(:get, "www.example.com", query: {street: ["foo", "bar"]})
            expect(pattern).to match(WebMock::RequestSignature.new(:get, "www.example.com/?street[]=foo&street[]=bar"))
            expect(pattern).not_to match(WebMock::RequestSignature.new(:get, "www.example.com/?street[]=bar&street[]=foo"))
          end

          it "matches nested indexed parameters" do
            request = WebMock::RequestSignature.new(:get, "www.example.com/?a[b][0]=x&a[b][1]=y&a[c]=z")
            expect(WebMock::RequestPattern.new(:get, "www.example.com",
              query: hash_including("a[b][1]" => "y"))).to match(request)
            expect(WebMock::RequestPattern.new(:get, "www.example.com",
              query: {"a[b][0]" => "x", "a[b][1]" => "y", "a[c]" => "z"})).to match(request)
            expect(WebMock::RequestPattern.new(:get, "www.example.com",
              query: {a: {b: ["x", "y"], c: "z"}})).to match(request)
          end

          it "matches an indexed query given as a string or in the URI" do
            expect(WebMock::RequestPattern.new(:get, "www.example.com",
              query: "street[1]=bar&street[0]=foo")).to match(indexed)
            expect(WebMock::RequestPattern.new(:get, "www.example.com/?street[1]=bar&street[0]=foo"))
              .to match(indexed)
          end

          it "does not change form body matching" do
            request = WebMock::RequestSignature.new(:post, "www.example.com",
              body: "street[0]=foo&street[1]=bar",
              headers: {"Content-Type" => "application/x-www-form-urlencoded"})
            expect(WebMock::RequestPattern.new(:post, "www.example.com",
              body: {street: ["foo", "bar"]})).to match(request)
            expect(WebMock::RequestPattern.new(:post, "www.example.com",
              body: hash_including(street: ["foo", "bar"]))).to match(request)
          end
        end

        context "when using query values notation as flat array" do
          before :all do
            WebMock::Config.instance.query_values_notation = :flat_array
          end

          it "does not match a hash_excluding pattern when the query is absent" do
            pattern = WebMock::RequestPattern.new(:get, "www.example.com", query: hash_excluding(a: "b"))
            expect(pattern).not_to match(WebMock::RequestSignature.new(:get, "www.example.com"))
          end

          it "should not match when repeated query params are not the same as declared as string" do
            expect(WebMock::RequestPattern.new(:get, "www.example.com", query: "a=b&a=c")).
              to match(WebMock::RequestSignature.new(:get, "www.example.com?a=b&a=c"))
          end

          it "should match repeated query params declared as a string in another order, as in the URL" do
            signature = WebMock::RequestSignature.new(:get, "www.example.com?a=c&a=b")
            expect(WebMock::RequestPattern.new(:get, "www.example.com", query: "a=c&a=b")).to match(signature)
            expect(WebMock::RequestPattern.new(:get, "www.example.com/?a=c&a=b")).to match(signature)
            unsorted = WebMock::RequestSignature.new(:get, Addressable::URI.parse("http://www.example.com:80/?a=c&a=b"))
            expect(WebMock::RequestPattern.new(:get, "www.example.com", query: "a=b&a=c")).to match(unsorted)
          end

          it "should match a repeated key that has no value" do
            pattern = WebMock::RequestPattern.new(:get, "www.example.com", query: "a=2&a")
            expect(pattern).to match(WebMock::RequestSignature.new(:get, "www.example.com?a&a=2"))
            expect(pattern).not_to match(WebMock::RequestSignature.new(:get, "www.example.com?a=&a=2"))
          end

          after :all do
            WebMock::Config.instance.query_values_notation = nil
          end
        end
      end

      describe "when uri is passed as Pathname" do
        it "should raise an ArgumentError" do
          expect {
            WebMock::RequestPattern.new(:get, Pathname.new("www.example.com"))
          }.to raise_error(ArgumentError, "URI should be a String, Regexp, Addressable::Template, a callable object, or respond to #to_str. Got: Pathname")
        end
      end
    end

    describe "when matching requests with body" do

      it "should match a request with Content-Type given more than once when no body pattern is declared" do
        expect(WebMock::RequestPattern.new(:post, "www.example.com")).
          to match(WebMock::RequestSignature.new(:post, "www.example.com", body: "abc",
            headers: {"Content-Type" => ["text/plain", "text/plain"]}))
      end

      it "should match body hash against a request with Content-Type given more than once" do
        expect(WebMock::RequestPattern.new(:post, "www.example.com", body: {"a" => "1"})).
          to match(WebMock::RequestSignature.new(:post, "www.example.com", body: '{"a":"1"}',
            headers: {"Content-Type" => ["application/json", "application/json"]}))
      end

      it "should match if request body and body pattern are the same" do
        expect(WebMock::RequestPattern.new(:get, "www.example.com", body: "abc")).
          to match(WebMock::RequestSignature.new(:get, "www.example.com", body: "abc"))
      end

      it "should match if request body matches regexp" do
        expect(WebMock::RequestPattern.new(:get, "www.example.com", body: /^abc$/)).
          to match(WebMock::RequestSignature.new(:get, "www.example.com", body: "abc"))
      end

      it "should not match if body pattern is different than request body" do
        expect(WebMock::RequestPattern.new(:get, "www.example.com", body: "def")).
          not_to match(WebMock::RequestSignature.new(:get, "www.example.com", body: "abc"))
      end

      it "should not match if request body doesn't match regexp pattern" do
        expect(WebMock::RequestPattern.new(:get, "www.example.com", body: /^abc$/)).
          not_to match(WebMock::RequestSignature.new(:get, "www.example.com", body: "xabc"))
      end

      it "should match if pattern doesn't have specified body" do
        expect(WebMock::RequestPattern.new(:get, "www.example.com")).
          to match(WebMock::RequestSignature.new(:get, "www.example.com", body: "abc"))
      end

      it "should not match if pattern has body specified as nil but request body is not empty" do
        expect(WebMock::RequestPattern.new(:get, "www.example.com", body: nil)).
          not_to match(WebMock::RequestSignature.new(:get, "www.example.com", body: "abc"))
      end

      it "should not match if pattern has empty body but request body is not empty" do
        expect(WebMock::RequestPattern.new(:get, "www.example.com", body: "")).
          not_to match(WebMock::RequestSignature.new(:get, "www.example.com", body: "abc"))
      end

      it "should not match if pattern has body specified but request has no body" do
        expect(WebMock::RequestPattern.new(:get, "www.example.com", body: "abc")).
          not_to match(WebMock::RequestSignature.new(:get, "www.example.com"))
      end

      it "should not match if pattern body is a hash but request has no body and content type is json" do
        expect(WebMock::RequestPattern.new(:post, "www.example.com", body: {a: '1'})).
          not_to match(WebMock::RequestSignature.new(:post, "www.example.com", headers: {content_type: 'application/json'}))
      end

      it "should not match if pattern body is a hash but request has no body and content type is xml" do
        expect(WebMock::RequestPattern.new(:post, "www.example.com", body: {a: '1'})).
          not_to match(WebMock::RequestSignature.new(:post, "www.example.com", headers: {content_type: 'application/xml'}))
      end

      it "should not match if pattern body is hash_including but request has no body and content type is json" do
        expect(WebMock::RequestPattern.new(:post, "www.example.com", body: WebMock::Matchers::HashIncludingMatcher.new({a: '1'}))).
          not_to match(WebMock::RequestSignature.new(:post, "www.example.com", headers: {content_type: 'application/json'}))
      end

      it "should not match if pattern body is a hash and the request body is binary data that is not valid UTF-8" do
        expect(WebMock::RequestPattern.new(:put, "www.example.com", body: {a: '1'})).
          not_to match(WebMock::RequestSignature.new(:put, "www.example.com",
            headers: {content_type: 'image/jpeg'}, body: "\xFF\xD8\xFF\xE0a=1".b))
      end

      it "should not match if pattern body is a hash and the request body without a content type is not valid UTF-8" do
        expect(WebMock::RequestPattern.new(:put, "www.example.com", body: {a: '1'})).
          not_to match(WebMock::RequestSignature.new(:put, "www.example.com", body: "\xFF\xD8\xFF\xE0a=1".b))
      end

      it "should not match if pattern body is an array but request has no body and content type is json" do
        expect(WebMock::RequestPattern.new(:post, "www.example.com", body: [{a: '1'}])).
          not_to match(WebMock::RequestSignature.new(:post, "www.example.com", headers: {content_type: 'application/json'}))
      end

      describe "for a multipart request" do
        let(:unsupported) { "WebMock does not support matching body for multipart/form-data requests yet :(" }

        def pattern(body)
          WebMock::RequestPattern.new(:post, "www.example.com", body: body)
        end

        def multipart_request(body = 'filename="a.txt"', content_type: 'multipart/form-data; boundary=x')
          WebMock::RequestSignature.new(:post, "www.example.com", headers: {content_type: content_type}, body: body)
        end

        it "should match a regexp or a string against the raw body" do
          expect(pattern(/filename="a/)).to match(multipart_request)
          expect(pattern('filename="a.txt"')).to match(multipart_request)
          expect(pattern(/filename="b/)).not_to match(multipart_request)
          expect(pattern('filename="b.txt"')).not_to match(multipart_request)
        end

        it "should give a lambda the raw body" do
          bodies = []
          expect(pattern(->(body) { bodies << body })).to match(multipart_request)
          expect(bodies).to eq(['filename="a.txt"'])
        end

        it "explains why a raw body pattern cannot match an unrecorded multipart body" do
          ['', nil, /x/].each do |body|
            expect { pattern(body).matches?(multipart_request(nil)) }.to raise_error(ArgumentError, /could not record this multipart body/)
          end
        end

        it "should match a regexp against a body that isn't valid UTF-8, such as a binary file" do
          request = multipart_request("filename=\"caf\u00e9.pdf\"\r\n\r\n\xFF\xFE".dup.force_encoding(Encoding::UTF_8))
          [/filename="caf/, /filename="caf/u, Regexp.new("caf\u00e9\\.pdf")].each do |regexp|
            expect(pattern(regexp)).to match(request)
          end
          expect(pattern(/filename="b\.pdf"/)).not_to match(request)
        end

        it "should match a regexp with non ASCII text, or one for UTF-8, against a binary body" do
          request = multipart_request("filename=\"caf\u00e9.pdf\"\r\n\r\n\xFF\xFE".b)
          [/filename="caf/u, Regexp.new("caf\u00e9\\.pdf")].each do |regexp|
            expect(pattern(regexp)).to match(request)
          end
        end

        it "should match a regexp for bytes against a body that isn't valid UTF-8" do
          request = multipart_request("a\xFF\xD8".dup.force_encoding(Encoding::UTF_8))
          expect(pattern(Regexp.new("\xFF\xD8".b, Regexp::NOENCODING))).to match(request)
        end

        it "should compare a string with the body as bytes, whatever their encodings" do
          body = "filename=\"caf\u00e9.txt\"\r\n\r\n\xFF".b
          expect(pattern(body.dup.force_encoding(Encoding::UTF_8))).to match(multipart_request(body))
          expect(pattern(body.dup.force_encoding(Encoding::UTF_8))).not_to match(multipart_request(body + "x"))
        end

        it "should match a regexp against the text, not the bytes, of a body that isn't valid UTF-8" do
          request = multipart_request("\u00e9\xFF".dup.force_encoding(Encoding::UTF_8))
          expect(pattern(/\A.{2}\z/)).to match(request)
          expect(pattern(/\A.{3}\z/)).not_to match(request)
        end

        it "should use the === of a regexp subclass also on a body that isn't valid UTF-8" do
          downcase_pattern = Class.new(Regexp) do
            def ===(body)
              super(body.downcase)
            end
          end
          request = multipart_request("FILENAME=\"A.TXT\"\r\n\r\n\xFF".dup.force_encoding(Encoding::UTF_8))
          expect(pattern(downcase_pattern.new('filename="a\.txt"'))).to match(request)
        end

        it "should use the === of a regexp subclass, as before" do
          size_pattern = Class.new(Regexp) do
            def ===(body)
              body.bytesize == 2
            end
          end
          request = multipart_request("a\xFF".dup.force_encoding(Encoding::UTF_8))
          expect(pattern(size_pattern.new("never in the body"))).to match(request)
        end

        it "should not raise for a hash pattern with a mixed case content type, as earlier versions did" do
          request = multipart_request('a=1', content_type: 'Multipart/Form-Data; boundary=x')
          expect { pattern({"a" => "1"}).matches?(request) }.not_to raise_error
        end

        [{"a" => "1"}, {}, [{"a" => "1"}], WebMock::Matchers::HashIncludingMatcher.new("a" => "1")].each do |body|
          it "should raise an error for a pattern that parses the body, such as #{body.inspect}" do
            expect { pattern(body).matches?(multipart_request) }.to raise_error(ArgumentError, unsupported)
          end
        end
      end

      it "should still compare a string with a body in another encoding as a string, outside multipart bodies" do
        request = WebMock::RequestSignature.new(:post, "www.example.com", body: "caf\u00e9".b)
        expect(WebMock::RequestPattern.new(:post, "www.example.com", body: "caf\u00e9")).not_to match(request)
      end

      it "should still raise for a regexp that can't be matched against a valid body in another encoding" do
        request = WebMock::RequestSignature.new(:post, "www.example.com",
          headers: {content_type: 'text/plain; charset=UTF-16LE'}, body: "\u4100".encode(Encoding::UTF_16LE))
        expect { WebMock::RequestPattern.new(:post, "www.example.com", body: /A/).matches?(request) }.
          to raise_error(Encoding::CompatibilityError)
      end

      it "should give a lambda a body that is a BasicObject, without calling methods on it" do
        body = Class.new(BasicObject).new
        request = WebMock::RequestSignature.new(:put, "www.example.com", body: body)
        expect(WebMock::RequestPattern.new(:put, "www.example.com", body: ->(given) { given.equal?(body) })).
          to match(request)
      end

      it "should match a multipart request with a mixed case content type, as earlier versions did" do
        expect(WebMock::RequestPattern.new(:post, "www.example.com", body: /filename=/)).
          to match(WebMock::RequestSignature.new(:post, "www.example.com",
            headers: {content_type: 'Multipart/Form-Data; boundary=x'}, body: 'filename="a.txt"'))
      end

      describe "when body in pattern is declared as a hash" do
        let(:body_hash) { {:a => '1', :b => 'five', 'c' => {'d' => ['e', 'f']}} }

        describe "for request with url encoded body" do
          it "should match when hash matches body" do
            expect(WebMock::RequestPattern.new(:post, 'www.example.com', body: body_hash)).
              to match(WebMock::RequestSignature.new(:post, "www.example.com", body: 'a=1&c[d][]=e&c[d][]=f&b=five'))
          end

          it "should match when hash matches body in different order of params" do
            expect(WebMock::RequestPattern.new(:post, 'www.example.com', body: body_hash)).
              to match(WebMock::RequestSignature.new(:post, "www.example.com", body: 'a=1&c[d][]=e&b=five&c[d][]=f'))
          end

          it "should match symbol values" do
            expect(WebMock::RequestPattern.new(:post, "www.example.com", body: {a: :b, c: [:d]})).
              to match(WebMock::RequestSignature.new(:post, "www.example.com", body: "a=b&c[]=d"))
          end

          it "uses the last value of a repeated bare field in a form body" do
            expect(WebMock::RequestPattern.new(:post, "www.example.com", body: {b: "new"})).
              to match(WebMock::RequestSignature.new(:post, "www.example.com", body: "b=old&b=new"))
          end

          it "should not match when hash doesn't match url encoded body" do
            expect(WebMock::RequestPattern.new(:post, 'www.example.com', body: body_hash)).
              not_to match(WebMock::RequestSignature.new(:post, "www.example.com", body: 'c[d][]=f&a=1&c[d][]=e'))
          end

          it "should match when a key has non ASCII characters" do
            expect(WebMock::RequestPattern.new(:post, 'www.example.com', body: {"pr\u00e9nom" => "Zo\u00e9"})).
              to match(WebMock::RequestSignature.new(:post, "www.example.com", body: 'pr%C3%A9nom=Zo%C3%A9'))
          end

          it "keeps binary and UTF-8 form fields under the same UTF-8 parent" do
            fields = {"é" => {"a" => "1", "\xFF".b => "2"}}
            request = WebMock::RequestSignature.new(:post, "www.example.com", body: "%C3%A9[a]=1&%C3%A9[%FF]=2")
            expect(WebMock::RequestPattern.new(:post, "www.example.com", body: fields)).to match(request)
          end

          it "should not match when body is not url encoded" do
            expect(WebMock::RequestPattern.new(:post, 'www.example.com', body: body_hash)).
              not_to match(WebMock::RequestSignature.new(:post, "www.example.com", body: 'foo bar'))
          end

          it "should match non string values whatever the case of the content type" do
            expect(WebMock::RequestPattern.new(:post, 'www.example.com', body: {a: 1})).
              to match(WebMock::RequestSignature.new(:post, "www.example.com",
                headers: {content_type: 'Application/X-WWW-Form-Urlencoded'}, body: 'a=1'))
          end

          it "should match non string values in hash_including and hash_excluding" do
            request = WebMock::RequestSignature.new(:post, "www.example.com",
              headers: {content_type: 'application/x-www-form-urlencoded'}, body: 'a=1&b=true')
            expect(WebMock::RequestPattern.new(:post, "www.example.com", body: WebMock::API.hash_including(a: 1, b: true))).to match(request)
            expect(WebMock::RequestPattern.new(:post, "www.example.com", body: WebMock::API.hash_excluding(a: 1))).not_to match(request)
          end

          it "compares numbers and booleans inside nested form matchers as strings" do
            request = WebMock::RequestSignature.new(:post, "www.example.com",
              headers: {content_type: 'application/x-www-form-urlencoded'}, body: 'item[id]=1&item[active]=true')
            including = {item: hash_including(id: 1, active: true)}
            excluding = {item: hash_excluding(id: 1)}

            expect(WebMock::RequestPattern.new(:post, "www.example.com", body: including)).to match(request)
            expect(WebMock::RequestPattern.new(:post, "www.example.com", body: excluding)).not_to match(request)
          end

          it "matches a form field inside a hash matcher in an array" do
            request = WebMock::RequestSignature.new(:post, "www.example.com",
              headers: {content_type: 'application/x-www-form-urlencoded'}, body: 'items[][id]=1&items[][id]=2')
            items = [WebMock::API.hash_including(id: 1), WebMock::API.hash_excluding(id: 1)]
            expect(WebMock::RequestPattern.new(:post, "www.example.com", body: {items: items})).to match(request)
          end

          it "keeps the original types when a form matcher is reused for JSON" do
            pattern = WebMock::BodyPattern.new({item: hash_including(id: 1)})
            expect(pattern.matches?('item[id]=1', 'application/x-www-form-urlencoded')).to be true
            expect(pattern.matches?('{"item":{"id":1}}', 'application/json')).to be true
            expect(pattern.matches?('{"item":{"id":"1"}}', 'application/json')).to be false
          end

          it "should match when hash contains regex values" do
            expect(WebMock::RequestPattern.new(:post, "www.example.com", body: {a: /^\w{5}$/, b: {c: /^\d{3}$/}})).
              to match(WebMock::RequestSignature.new(:post, "www.example.com", body: 'a=abcde&b[c]=123'))
          end

          it "should not match when hash does not contains regex values" do
            expect(WebMock::RequestPattern.new(:post, "www.example.com", body: {a: /^\d+$/, b: {c: /^\d{3}$/}})).
              not_to match(WebMock::RequestSignature.new(:post, "www.example.com", body: 'a=abcde&b[c]=123'))
          end

          context 'body is an hash with an array of hashes' do
            let(:body_hash) { {a: [{'b' => '1'}, {'b' => '2'}]} }

            it "should match when hash matches body" do
              expect(WebMock::RequestPattern.new(:post, 'www.example.com', body: body_hash)).
                to match(WebMock::RequestSignature.new(:post, "www.example.com", body: 'a[][b]=1&a[][b]=2'))
            end
          end

          context 'body is an hash with more than ten indexed hashes' do
            let(:body_hash) { {a: (0..10).map { |i| {'b' => i.to_s} }} }

            it "should match when hash matches body" do
              expect(WebMock::RequestPattern.new(:post, 'www.example.com', body: body_hash)).
                to match(WebMock::RequestSignature.new(:post, "www.example.com", body: (0..10).map { |i| "a[#{i}][b]=#{i}" }.join('&')))
            end
          end

          context 'body is an hash with indexed hashes nested in an array of hashes' do
            let(:body_hash) { {a: [{'b' => [{'c' => '1'}, {'c' => '2'}]}]} }

            it "should match when hash matches body" do
              expect(WebMock::RequestPattern.new(:post, 'www.example.com', body: body_hash)).
                to match(WebMock::RequestSignature.new(:post, "www.example.com", body: 'a[][b][0][c]=1&a[][b][1][c]=2'))
            end
          end

          context 'body is an hash with an array of hashes with the same nested keys' do
            let(:body_hash) { {items: [{'address' => {'city' => 'X'}}, {'address' => {'city' => 'Y'}}]} }

            it "should match when hash matches body" do
              expect(WebMock::RequestPattern.new(:post, 'www.example.com', body: body_hash)).
                to match(WebMock::RequestSignature.new(:post, "www.example.com", body: 'items[][address][city]=X&items[][address][city]=Y'))
            end
          end

          context 'body is an hash with an array of hashes with multiple keys' do
            let(:body_hash) { {a: [{'b' => '1', 'a' => '2'}, {'b' => '3'}]} }

            it "should match when hash matches body" do
              expect(WebMock::RequestPattern.new(:post, 'www.example.com', body: body_hash)).
                to match(WebMock::RequestSignature.new(:post, "www.example.com", body: 'a[][b]=1&a[][a]=2&a[][b]=3'))
            end
          end
        end

        describe "for request with json body and content type is set to json" do
          shared_examples "a json body" do
            it "should match when hash matches body" do
              expect(WebMock::RequestPattern.new(:post, 'www.example.com', body: body_hash)).
                to match(WebMock::RequestSignature.new(:post, "www.example.com", headers: {content_type: content_type},
                                                           body: "{\"a\":\"1\",\"c\":{\"d\":[\"e\",\"f\"]},\"b\":\"five\"}"))
                end

            it "should match if hash matches body in different form" do
              expect(WebMock::RequestPattern.new(:post, 'www.example.com', body: body_hash)).
                to match(WebMock::RequestSignature.new(:post, "www.example.com", headers: {content_type: content_type},
                                                           body: "{\"a\":\"1\",\"b\":\"five\",\"c\":{\"d\":[\"e\",\"f\"]}}"))
                end

            it "should match if the request body has a top level array" do
              expect(WebMock::RequestPattern.new(:post, 'www.example.com', body: [{a: 1}])).
                to match(WebMock::RequestSignature.new(:post, "www.example.com",
                headers: {content_type: content_type}, body: "[{\"a\":1}]"))
            end

            it "should match a hash with integer keys" do
              expect(WebMock::RequestPattern.new(:post, 'www.example.com', body: {1 => "a", "b" => {2 => "c"}})).
                to match(WebMock::RequestSignature.new(:post, "www.example.com",
                headers: {content_type: content_type}, body: "{\"1\":\"a\",\"b\":{\"2\":\"c\"}}"))
            end

            it "should match symbol values" do
              signature = WebMock::RequestSignature.new(:post, "www.example.com",
                headers: {content_type: content_type}, body: "{\"a\":\"b\",\"c\":[\"d\",{\"e\":\"f\"}]}")
              expect(WebMock::RequestPattern.new(:post, 'www.example.com', body: {a: :b, c: [:d, {e: :f}]})).
                to match(signature)
              expect(WebMock::RequestPattern.new(:post, 'www.example.com', body: {a: :x, c: [:d, {e: :f}]})).
                not_to match(signature)
              expect(WebMock::RequestPattern.new(:post, 'www.example.com', body: WebMock::API.hash_including(a: :b))).
                to match(signature)
            end

            it "should compare symbols inside nested RSpec matchers as strings" do
              mocks = RSpec::Mocks::ArgumentMatchers
              including = mocks::HashIncludingMatcher.new({role: :admin})
              excluding = mocks::HashExcludingMatcher.new({role: :admin})
              array_including = mocks::ArrayIncludingMatcher.new([:admin])
              array_excluding = mocks::ArrayExcludingMatcher.new([:admin])
              nested = mocks::ArrayIncludingMatcher.new([mocks::HashIncludingMatcher.new({role: :admin})])

              matches = lambda do |matcher, json|
                WebMock::RequestPattern.new(:post, "www.example.com", body: {user: matcher}).matches?(
                  WebMock::RequestSignature.new(:post, "www.example.com",
                    headers: {content_type: content_type}, body: "{\"user\":#{json}}"))
              end
              expect(matches.(including, '{"role":"admin","a":1}')).to be(true)
              expect(matches.(including, '{"role":"guest"}')).to be(false)
              expect(matches.(excluding, '{"role":"admin"}')).to be(false)
              expect(matches.(excluding, '{"role":"guest"}')).to be(true)
              expect(matches.(array_including, '["admin","a"]')).to be(true)
              expect(matches.(array_including, '["guest"]')).to be(false)
              expect(matches.(array_excluding, '["admin"]')).to be(false)
              expect(matches.(array_excluding, '["guest"]')).to be(true)
              expect(matches.(nested, '[{"role":"admin"}]')).to be(true)
            end

            it "should not match if the request body has a different top level array" do
              expect(WebMock::RequestPattern.new(:post, 'www.example.com', body: ["a", "b"])).
                not_to match(WebMock::RequestSignature.new(:post, "www.example.com",
                headers: {content_type: content_type}, body: "[\"a\", \"c\"]"))
            end

            it "should not match when body is not json" do
              expect(WebMock::RequestPattern.new(:post, 'www.example.com', body: body_hash)).
                not_to match(WebMock::RequestSignature.new(:post, "www.example.com",
                                                               headers: {content_type: content_type}, body: "[foo bar"))
            end

            it "should not match if request body is different" do
              expect(WebMock::RequestPattern.new(:post, 'www.example.com', body: {a: 1, b: 2})).
                not_to match(WebMock::RequestSignature.new(:post, "www.example.com",
                headers: {content_type: content_type}, body: "{\"a\":1,\"c\":null}"))
            end

            it "should not match if request body is has less params than pattern" do
              expect(WebMock::RequestPattern.new(:post, 'www.example.com', body: {a: 1, b: 2})).
                not_to match(WebMock::RequestSignature.new(:post, "www.example.com",
                headers: {content_type: content_type}, body: "{\"a\":1}"))
            end

            it "should not match if request body is has more params than pattern" do
              expect(WebMock::RequestPattern.new(:post, 'www.example.com', body: {a: 1})).
                not_to match(WebMock::RequestSignature.new(:post, "www.example.com",
                headers: {content_type: content_type}, body: "{\"a\":1,\"c\":1}"))
            end
          end

          context "standard application/json" do
            let(:content_type) { 'application/json' }
            it_behaves_like "a json body"
          end

          context "custom json content type" do
            let(:content_type) { 'application/vnd.api+json' }
            it_behaves_like "a json body"
          end

          context "json content type with a suffix and parameters" do
            let(:content_type) { 'application/problem+json; charset=utf-8' }
            it_behaves_like "a json body"
          end

          context "json content type in mixed case" do
            let(:content_type) { 'Application/JSON' }
            it_behaves_like "a json body"
          end

          def json_request(body)
            WebMock::RequestSignature.new(:post, "www.example.com", headers: {content_type: 'application/json'}, body: body)
          end

          it "matches a body with an escaped backslash in a string (#432)" do
            pattern = WebMock::RequestPattern.new(:post, 'www.example.com', body: {data: "{\"url\":\"/p?w=1\\u0026h=2\"}"})
            expect(pattern).to match(json_request('{"data":"{\"url\":\"/p?w=1\\\\u0026h=2\"}"}'))
          end

          it "matches a number with an exponent as the number it is" do
            expect(WebMock::RequestPattern.new(:post, 'www.example.com', body: {amount: 1e20})).
              to match(json_request('{"amount":1e+20}'))
            expect(WebMock::RequestPattern.new(:post, 'www.example.com', body: {amount: "1e+20"})).
              not_to match(json_request('{"amount":1e+20}'))
          end

          it "does not match a body with an unquoted date" do
            expect(WebMock::RequestPattern.new(:post, 'www.example.com', body: {a: "2020-01-01"})).
              not_to match(json_request('{"a": 2020-01-01}'))
          end

          it "matches a body with duplicate keys by the last value, without a warning" do
            pattern = WebMock::RequestPattern.new(:post, 'www.example.com', body: {a: 2})
            expect { expect(pattern).to match(json_request('{"a":1,"a":2}')) }.not_to output.to_stderr
          end

          it "does not match a body that isn't valid JSON" do
            ["{a: 1}", "{'a': 1}", "{\"a\": 1,}"].each do |body|
              expect(WebMock::RequestPattern.new(:post, 'www.example.com', body: {a: 1})).not_to match(json_request(body))
              expect(WebMock::RequestPattern.new(:post, 'www.example.com', body: hash_including(a: 1))).not_to match(json_request(body))
            end
            expect(WebMock::RequestPattern.new(:post, 'www.example.com', body: ["a", 1])).not_to match(json_request("['a', 1]"))
          end

          it "gives a lambda in the pattern the value JSON.parse returns" do
            pattern = WebMock::RequestPattern.new(:post, 'www.example.com', body: {a: ->(value) { value.is_a?(Float) && value == 1e20 }})
            expect(pattern).to match(json_request('{"a":1e+20}'))
          end

          it "raises an error from a lambda in the pattern" do
            pattern = WebMock::RequestPattern.new(:post, 'www.example.com', body: {a: ->(_value) { raise ArgumentError, "from the pattern" }})
            expect { pattern.matches?(json_request('{"a":1}')) }.to raise_error(ArgumentError, "from the pattern")
          end

          it "calls a lambda in the pattern once" do
            calls = 0
            pattern = WebMock::RequestPattern.new(:post, 'www.example.com', body: {a: ->(_value) { calls += 1; false }})
            expect(pattern).not_to match(json_request('{"a":1}'))
            expect(calls).to eq(1)
          end
        end

        describe "for request with xml body and content type is set to xml" do
          let(:body_hash) { {"opt" => {:a => '1', :b => 'five', 'c' => {'d' => ['e', 'f']}}} }

          shared_examples "a xml body" do
            it "should match when hash matches body" do
              expect(WebMock::RequestPattern.new(:post, 'www.example.com', body: body_hash)).
                to match(WebMock::RequestSignature.new(:post, "www.example.com", headers: {content_type: content_type},
                                                           body: "<opt a=\"1\" b=\"five\">\n  <c>\n    <d>e</d>\n    <d>f</d>\n  </c>\n</opt>\n"))
                end

            it "should match if hash matches body in different form" do
              expect(WebMock::RequestPattern.new(:post, 'www.example.com', body: body_hash)).
                to match(WebMock::RequestSignature.new(:post, "www.example.com", headers: {content_type: content_type},
                                                           body: "<opt b=\"five\" a=\"1\">\n  <c>\n    <d>e</d>\n    <d>f</d>\n  </c>\n</opt>\n"))
                end

            it "should not match when body is not xml" do
              expect(WebMock::RequestPattern.new(:post, 'www.example.com', body: body_hash)).
                not_to match(WebMock::RequestSignature.new(:post, "www.example.com",
                                                               headers: {content_type: content_type}, body: "<foo bar"))
                end

            it "matches when the content type include a charset" do
              expect(WebMock::RequestPattern.new(:post, 'www.example.com', body: body_hash)).
                to match(WebMock::RequestSignature.new(:post, "www.example.com", headers: {content_type: "#{content_type};charset=UTF-8"},
                                                           body: "<opt a=\"1\" b=\"five\">\n  <c>\n    <d>e</d>\n    <d>f</d>\n  </c>\n</opt>\n"))

            end
          end

          context "standard application/xml" do
            let(:content_type) { 'application/xml' }
            it_behaves_like "a xml body"
          end

          context "custom xml content type" do
            let(:content_type) { 'application/atom+xml' }
            it_behaves_like "a xml body"
          end

          context "xml content type outside the application media type" do
            let(:content_type) { 'image/svg+xml' }
            it_behaves_like "a xml body"
          end
        end
      end

      describe "when body in a pattern has nested RSpec hash matchers" do
        let(:signature) do
          WebMock::RequestSignature.new(:post, "www.example.com",
            headers: {content_type: 'application/json'}, body: '{"outer":{"tags":["ok!"],"b":{"c":"1"},"x":1}}')
        end

        it "should compare nested values the way RSpec does" do
          including = RSpec::Mocks::ArgumentMatchers::HashIncludingMatcher.new({"tags" => [/^ok/], "b" => {"c" => /\d/}})
          excluding = RSpec::Mocks::ArgumentMatchers::HashExcludingMatcher.new({"tags" => [/^ok/]})
          expect(WebMock::RequestPattern.new(:post, "www.example.com", body: {outer: including})).to match(signature)
          expect(WebMock::RequestPattern.new(:post, "www.example.com", body: {outer: excluding})).not_to match(signature)
        end

        it "should match symbol keys against the parsed body" do
          including = RSpec::Mocks::ArgumentMatchers::HashIncludingMatcher.new({tags: [/^ok/], b: {c: "1"}})
          expect(WebMock::RequestPattern.new(:post, "www.example.com", body: {outer: including})).to match(signature)
        end

        it "should match symbol keys of hashes in RSpec array matchers" do
          signature = WebMock::RequestSignature.new(:post, "www.example.com",
            headers: {content_type: 'application/json'}, body: '{"items":[{"id":2}]}')
          [
            [RSpec::Mocks::ArgumentMatchers::ArrayIncludingMatcher.new([{id: 2}]), true],
            [RSpec::Mocks::ArgumentMatchers::ArrayIncludingMatcher.new([RSpec::Mocks::ArgumentMatchers::HashIncludingMatcher.new({id: 2})]), true],
            [RSpec::Mocks::ArgumentMatchers::ArrayIncludingMatcher.new([RSpec::Mocks::ArgumentMatchers::HashExcludingMatcher.new({id: 2})]), false],
            [RSpec::Mocks::ArgumentMatchers::ArrayExcludingMatcher.new([{id: 2}]), false]
          ].each do |items, matches|
            pattern = WebMock::RequestPattern.new(:post, "www.example.com",
              body: RSpec::Mocks::ArgumentMatchers::HashIncludingMatcher.new({items: items}))
            expect(pattern.matches?(signature)).to(matches ? be_truthy : be_falsey)
          end
        end

        it "should keep a custom matcher that is a BasicObject" do
          matcher = Class.new(BasicObject) { def ===(other) ::String === other end }.new
          expect(WebMock::RequestPattern.new(:post, "www.example.com", body: {outer: {"tags" => [matcher]}})).
            to match(WebMock::RequestSignature.new(:post, "www.example.com",
              headers: {content_type: 'application/json'}, body: '{"outer":{"tags":["ok!"]}}'))
        end
      end

      describe "when body in a pattern is declared as a partial hash matcher" do
        let(:signature) { WebMock::RequestSignature.new(:post, "www.example.com", body: 'a=1&c[d][]=e&c[d][]=f&b=five') }

        it "should match when query params are declared as HashIncluding matcher matching params" do
          expect(WebMock::RequestPattern.new(:post, "www.example.com",
          body: WebMock::Matchers::HashIncludingMatcher.new({:a => '1', 'c' => {'d' => ['e', 'f']}}))).
            to match(signature)
        end

        it "should not match when query params are declared as HashIncluding matcher not matching params" do
          expect(WebMock::RequestPattern.new(:post, "www.example.com",
          body: WebMock::Matchers::HashIncludingMatcher.new({:x => '1', 'c' => {'d' => ['e', 'f']}}))).
            not_to match(signature)
        end

        it "should match when query params are declared as RSpec HashIncluding matcher matching params" do
          expect(WebMock::RequestPattern.new(:post, "www.example.com",
          body: RSpec::Mocks::ArgumentMatchers::HashIncludingMatcher.new({:a => '1', 'c' => {'d' => ['e', 'f']}}))).
            to match(signature)
        end

        it "should not match when query params are declared as RSpec HashIncluding matcher not matching params" do
          expect(WebMock::RequestPattern.new(:post, "www.example.com",
          body: RSpec::Mocks::ArgumentMatchers::HashIncludingMatcher.new({:x => '1', 'c' => {'d' => ['e', 'f']}}))).
            not_to match(signature)
        end

        it "should match when body is declared as HashIncluding matcher with a regexp matching a param" do
          expect(WebMock::RequestPattern.new(:post, "www.example.com",
          body: WebMock::Matchers::HashIncludingMatcher.new({:a => /\d/}))).
            to match(signature)
        end

        it "should not match when body is declared as HashIncluding matcher with a regexp not matching a param" do
          expect(WebMock::RequestPattern.new(:post, "www.example.com",
          body: WebMock::Matchers::HashIncludingMatcher.new({:b => /\d/}))).
            not_to match(signature)
        end

        it "should match when query params are declared as HashExcluding matcher matching params" do
          expect(WebMock::RequestPattern.new(:post, "www.example.com",
          body: WebMock::Matchers::HashExcludingMatcher.new({:x => '1'}))).
            to match(signature)
        end

        it "should not match when query params are declared as HashExcluding matcher not matching params" do
          expect(WebMock::RequestPattern.new(:post, "www.example.com",
          body: WebMock::Matchers::HashExcludingMatcher.new({:a => '1'}))).
            not_to match(signature)
        end

        it "should match when query params are declared as RSpec HashExcluding matcher matching params" do
          expect(WebMock::RequestPattern.new(:post, "www.example.com",
          body: RSpec::Mocks::ArgumentMatchers::HashExcludingMatcher.new({:x => '1'}))).
            to match(signature)
        end

        it "should not match when query params are declared as RSpec HashExcluding matcher not matching params" do
          expect(WebMock::RequestPattern.new(:post, "www.example.com",
          body: RSpec::Mocks::ArgumentMatchers::HashExcludingMatcher.new({:a => '1'}))).
            not_to match(signature)
        end

        it "should not match when body is declared as RSpec HashExcluding matcher with a key given without a value" do
          expect(WebMock::RequestPattern.new(:post, "www.example.com",
          body: RSpec::Mocks::ArgumentMatchers::HashExcludingMatcher.new({:a => RSpec::Mocks::ArgumentMatchers::AnyArgMatcher::INSTANCE}))).
            not_to match(signature)
        end

        it "should not match when body is declared as RSpec HashExcluding matcher with a regexp matching a param" do
          expect(WebMock::RequestPattern.new(:post, "www.example.com",
          body: RSpec::Mocks::ArgumentMatchers::HashExcludingMatcher.new({:b => /five/}))).
            not_to match(signature)
        end

        it "should match when body is declared as RSpec HashExcluding matcher with a regexp not matching any param" do
          expect(WebMock::RequestPattern.new(:post, "www.example.com",
          body: RSpec::Mocks::ArgumentMatchers::HashExcludingMatcher.new({:b => /six/}))).
            to match(signature)
        end
      end
    end

    it "should match if pattern and request have the same headers" do
      expect(WebMock::RequestPattern.new(:get, "www.example.com", headers: {'Content-Type' => 'image/jpeg'})).
        to match(WebMock::RequestSignature.new(:get, "www.example.com", headers: {'Content-Type' => 'image/jpeg'}))
    end

    it "should match if pattern headers values are regexps matching request header values" do
      expect(WebMock::RequestPattern.new(:get, "www.example.com", headers: {'Content-Type' => %r{^image/jpeg$}})).
        to match(WebMock::RequestSignature.new(:get, "www.example.com", headers: {'Content-Type' => 'image/jpeg'}))
    end

    it "should not match if pattern has different value of header than request" do
      expect(WebMock::RequestPattern.new(:get, "www.example.com", headers: {'Content-Type' => 'image/png'})).
        not_to match(WebMock::RequestSignature.new(:get, "www.example.com", headers: {'Content-Type' => 'image/jpeg'}))
    end

    it "should not match if pattern header value regexp doesn't match request header value" do
      expect(WebMock::RequestPattern.new(:get, "www.example.com", headers: {'Content-Type' => %r{^image\/jpeg$}})).
        not_to match(WebMock::RequestSignature.new(:get, "www.example.com", headers: {'Content-Type' => 'image/jpegx'}))
    end

    it "should match if request has more headers than request pattern" do
      expect(WebMock::RequestPattern.new(:get, "www.example.com", headers: {'Content-Type' => 'image/jpeg'})).
        to match(WebMock::RequestSignature.new(:get, "www.example.com", headers: {'Content-Type' => 'image/jpeg', 'Content-Length' => '8888'}))
    end

    it "should not match if request has less headers than the request pattern" do
      expect(WebMock::RequestPattern.new(:get, "www.example.com", headers: {'Content-Type' => 'image/jpeg', 'Content-Length' => '8888'})).
        not_to match(WebMock::RequestSignature.new(:get, "www.example.com", headers: {'Content-Type' => 'image/jpeg'}))
    end

    it "matches header keys given in different cases or as Ruby symbols" do
      expect(WebMock::RequestPattern.new(:get, "www.example.com", headers: {'ContentLength' => '8888', 'Content-type' => 'image/png'})).
        to match(WebMock::RequestSignature.new(:get, "www.example.com", headers: {:ContentLength => 8888, :content_type => 'image/png'}))
    end

    it "should match is pattern doesn't have specified headers" do
      expect(WebMock::RequestPattern.new(:get, "www.example.com")).
        to match(WebMock::RequestSignature.new(:get, "www.example.com", headers: {'A' => 'a'}))
    end

    it "should not match if pattern has nil headers but request has headers" do
      expect(WebMock::RequestPattern.new(:get, "www.example.com", headers: nil)).
        not_to match(WebMock::RequestSignature.new(:get, "www.example.com", headers: {'A' => 'a'}))
    end

    it "should not match if pattern has empty headers but request has headers" do
      expect(WebMock::RequestPattern.new(:get, "www.example.com", headers: {})).
        not_to match(WebMock::RequestSignature.new(:get, "www.example.com", headers: {'A' => 'a'}))
    end

    it "should not match if pattern has specified headers but request has nil headers" do
      expect(WebMock::RequestPattern.new(:get, "www.example.com", headers: {'A'=>'a'})).
        not_to match(WebMock::RequestSignature.new(:get, "www.example.com"))
    end

    it "should not match if pattern has specified headers but request has empty headers" do
      expect(WebMock::RequestPattern.new(:get, "www.example.com", headers: {'A'=>'a'})).
        not_to match(WebMock::RequestSignature.new(:get, "www.example.com", headers: {}))
    end

    describe "when headers are declared with hash_including or hash_excluding" do
      def signature(headers)
        WebMock::RequestSignature.new(:get, "www.example.com", headers: headers)
      end

      def pattern(headers)
        WebMock::RequestPattern.new(:get, "www.example.com", headers: headers)
      end

      it "should match when the request has the given headers, with names in any form" do
        expect(pattern(hash_including('custom_header' => 'value', content_length: 8888))).
          to match(signature('Custom_Header' => 'value', 'Content-Length' => '8888', 'A' => 'a'))
        expect(pattern(hash_including('Custom-Header' => 'value'))).not_to match(signature('Custom-Header' => 'other'))
        expect(pattern(hash_including('Custom-Header' => 'value'))).not_to match(signature('A' => 'a'))
      end

      it "should match a header given without a value whatever its value is" do
        expect(pattern(hash_including('Authorization'))).to match(signature('Authorization' => 'Bearer 1'))
        expect(pattern(hash_including('Authorization'))).not_to match(signature('A' => 'a'))
      end

      it "should keep matchers as values" do
        expect(pattern(hash_including('X-Token' => /\Aab/))).to match(signature('X-Token' => 'abc'))
        expect(pattern(hash_including('X-Token' => /\Aab/))).not_to match(signature('X-Token' => 'cba'))
      end

      it "should match repeated headers given as an array, in any order" do
        expect(pattern(hash_including('Accept' => ['b', 'a']))).to match(signature('Accept' => ['a', 'b']))
      end

      it "should match when the request doesn't have the excluded headers" do
        expect(pattern(hash_excluding('Authorization'))).to match(signature('A' => 'a'))
        expect(pattern(hash_excluding('Authorization'))).to match(signature(nil))
        expect(pattern(hash_excluding('Authorization'))).not_to match(signature('Authorization' => 'Bearer 1'))
        expect(pattern(hash_excluding(x_token: 'abc'))).to match(signature('X-Token' => 'other'))
        expect(pattern(hash_excluding(x_token: 'abc'))).not_to match(signature('X-Token' => 'abc'))
      end

      it "should accept WebMock's own matchers" do
        matcher = WebMock::Matchers::HashIncludingMatcher.new(custom_header: 'value')
        expect(pattern(matcher)).to match(signature('Custom-Header' => 'value'))
      end

      it "should describe itself with the matcher" do
        expect(pattern(hash_including('x_token' => 'abc')).to_s).
          to eq('GET http://www.example.com/ with headers hash_including({"X_Token" => "abc"})')
        expect(pattern(hash_excluding('Authorization')).to_s).
          to eq('GET http://www.example.com/ with headers hash_excluding("Authorization")')
        expect(pattern(WebMock::API.hash_including('Authorization', 'X-Token' => /\Aab/)).to_s).
          to eq('GET http://www.example.com/ with headers hash_including("Authorization", {"X-Token" => /\Aab/})')
        expect(pattern(hash_including({})).to_s).to eq('GET http://www.example.com/ with headers hash_including({})')
      end

      it "should describe a matcher value without values it saw in earlier requests" do
        request_pattern = pattern(hash_including('Authorization' => a_string_including('Bearer ')))
        expect(request_pattern).to match(signature('Authorization' => 'Bearer secret'))
        expect(request_pattern.to_s).to include('hash_including({"Authorization" => a string including "Bearer "})')
        expect(request_pattern.to_s).not_to include('secret')
      end

      it "should show a matcher without a description by its class, without values it saw" do
        matcher_class = Class.new do
          include RSpec::Matchers::Composable

          def self.name
            "TokenMatcher"
          end

          def matches?(value)
            @actual = value
            value.start_with?("Bearer ")
          end

          def failure_message
            "expected a bearer token"
          end
        end
        request_pattern = pattern(hash_including('Authorization' => matcher_class.new))
        expect(request_pattern).to match(signature('Authorization' => 'Bearer secret'))
        expect(request_pattern.to_s).to include('hash_including({"Authorization" => #<TokenMatcher>})')
      end

      it "should compare strings, symbols, numbers, true, false and nil as text" do
        expect(pattern(hash_including('X-Count' => 3, 'X-Mode' => :fast, 'X-Flag' => true))).
          to match(signature('X-Count' => '3', 'X-Mode' => 'fast', 'X-Flag' => 'true'))
      end

      it "should compare values that don't define their own ===, such as a URI or a Time, as text" do
        expect(pattern(hash_including('Location' => URI('https://example.org')))).
          to match(signature('Location' => 'https://example.org'))
        expect(pattern(hash_excluding('Location' => URI('https://example.org')))).
          not_to match(signature('Location' => 'https://example.org'))
        time = Time.utc(2026, 1, 2)
        expect(pattern(hash_including('X-Time' => time))).to match(signature('X-Time' => time.to_s))
        expect(pattern(hash_including('Accept' => double("type", to_s: "text/plain")))).
          to match(signature('Accept' => 'text/plain'))
      end

      it "should compare values that define ===, such as a class, a range or a lambda, with ===" do
        expect(pattern(hash_including('X-Id' => String))).to match(signature('X-Id' => 'abc'))
        expect(pattern(hash_including('X-Size' => ('a'..'c')))).to match(signature('X-Size' => 'b'))
        expect(pattern(hash_including('X-Size' => ('a'..'c')))).not_to match(signature('X-Size' => 'd'))
        expect(pattern(hash_including('X-Token' => ->(value) { value.start_with?('ab') }))).
          to match(signature('X-Token' => 'abc'))
        expect(pattern(hash_excluding('X-Id' => String))).not_to match(signature('X-Id' => 'abc'))
      end

      it "should show a matcher whose description raises by its class" do
        [NoMethodError, NotImplementedError].each do |error|
          matcher_class = Class.new do
            define_singleton_method(:name) { "BrokenDescription" }
            define_method(:===) { |_value| true }
            define_method(:description) { raise error }
          end
          expect(pattern(hash_including('X-Token' => matcher_class.new)).to_s).
            to include('hash_including({"X-Token" => #<BrokenDescription>})')
        end
      end

      it "should keep RSpec's argument matchers, such as kind_of, as matchers" do
        expect(pattern(hash_including('X-Token' => kind_of(String)))).to match(signature('X-Token' => 'abc'))
      end

      it "should accept a custom matcher that is a BasicObject" do
        matcher = Class.new(BasicObject) { def ===(value) value == 'v' end }.new
        expect(pattern(hash_including('X-Token' => matcher))).to match(signature('X-Token' => 'v'))
        expect(pattern(hash_including('X-Token' => matcher)).to_s).to include('"X-Token" => a custom matcher')
      end

      it "should raise a clear error for matchers in an array of values" do
        expect { pattern(hash_including('Accept' => [/json/])) }.
          to raise_error(ArgumentError, /can't have matchers in an array of values, as given for Accept/)
      end

      it "should raise a clear error when combined with basic_auth" do
        expect {
          WebMock::RequestPattern.new(:get, "www.example.com", headers: hash_including('A' => 'a'), basic_auth: ['user', 'pass'])
        }.to raise_error(ArgumentError, /basic_auth can't be combined with headers given as hash_including or hash_excluding/)
      end
    end

    describe "when headers are declared with a collection other than a hash" do
      it "should combine with basic_auth, as before" do
        collection_class = Class.new do
          include Enumerable

          def initialize(headers)
            @headers = headers
          end

          def each(&block)
            @headers.each(&block)
          end

          def []=(name, value)
            @headers[name] = value
          end
        end
        request_pattern = WebMock::RequestPattern.new(:get, "www.example.com",
          headers: collection_class.new('X-Trace' => 'yes'), basic_auth: ['user', 'pass'])
        expect(request_pattern).to match(WebMock::RequestSignature.new(:get, "www.example.com",
          headers: {'X-Trace' => 'yes', 'Authorization' => 'Basic dXNlcjpwYXNz'}))
      end

      it "should accept a BasicObject collection, as before" do
        basic_collection = Class.new(BasicObject) do
          include ::Enumerable

          def each
            yield ['X-Token', 'v']
          end
        end
        expect(WebMock::RequestPattern.new(:get, "www.example.com", headers: basic_collection.new)).
          to match(WebMock::RequestSignature.new(:get, "www.example.com", headers: {'X-Token' => 'v'}))
      end
    end

    it "should match if block given in pattern evaluates request to true" do
      expect(WebMock::RequestPattern.new(:get, "www.example.com").with { |request| true }).
        to match(WebMock::RequestSignature.new(:get, "www.example.com"))
    end

    it "should not match if block given in pattrn evaluates request to false" do
      expect(WebMock::RequestPattern.new(:get, "www.example.com").with { |request| false }).
        not_to match(WebMock::RequestSignature.new(:get, "www.example.com"))
    end

    it "should yield block with request signature" do
      signature = WebMock::RequestSignature.new(:get, "www.example.com")
      expect(WebMock::RequestPattern.new(:get, "www.example.com").with { |request| request == signature }).
        to match(signature)
    end

    describe "when proxy pattern" do
      it "rejects a proxy URL without a hostname" do
        expect { WebMock::RequestPattern.new(:get, "www.example.com", proxy: "http://") }.
          to raise_error(ArgumentError, /proxy URL with a host/)
      end

      it "should match when proxy hash matches exactly" do
        proxy = {"host" => "proxy.example.com", "port" => 8080}
        expect(WebMock::RequestPattern.new(:get, "www.example.com", proxy: {"host" => "proxy.example.com", "port" => 8080})).
          to match(WebMock::RequestSignature.new(:get, "www.example.com", proxy: proxy))
      end

      it "should match when proxy pattern is a subset of request proxy" do
        proxy = {"host" => "proxy.example.com", "port" => 8080, "username" => "user"}
        expect(WebMock::RequestPattern.new(:get, "www.example.com", proxy: {"host" => "proxy.example.com"})).
          to match(WebMock::RequestSignature.new(:get, "www.example.com", proxy: proxy))
      end

      it "should not match when proxy hash does not match" do
        proxy = {"host" => "other-proxy.example.com", "port" => 8080}
        expect(WebMock::RequestPattern.new(:get, "www.example.com", proxy: {"host" => "proxy.example.com", "port" => 8080})).
          not_to match(WebMock::RequestSignature.new(:get, "www.example.com", proxy: proxy))
      end

      it "should not match hash pattern when request has no proxy" do
        expect(WebMock::RequestPattern.new(:get, "www.example.com", proxy: {"host" => "proxy.example.com"})).
          not_to match(WebMock::RequestSignature.new(:get, "www.example.com", proxy: nil))
      end

      it "should match when proxy pattern is a string matching the proxy URI" do
        proxy = {"host" => "proxy.example.com", "port" => 8080}
        expect(WebMock::RequestPattern.new(:get, "www.example.com", proxy: "http://proxy.example.com:8080")).
          to match(WebMock::RequestSignature.new(:get, "www.example.com", proxy: proxy))
      end

      it "should not match when proxy pattern is a string not matching the proxy URI" do
        proxy = {"host" => "proxy.example.com", "port" => 8080}
        expect(WebMock::RequestPattern.new(:get, "www.example.com", proxy: "http://other-proxy.example.com:8080")).
          not_to match(WebMock::RequestSignature.new(:get, "www.example.com", proxy: proxy))
      end

      it "should match when proxy pattern is a regexp matching the proxy URI" do
        proxy = {"host" => "proxy.example.com", "port" => 8080}
        expect(WebMock::RequestPattern.new(:get, "www.example.com", proxy: /proxy\.example/)).
          to match(WebMock::RequestSignature.new(:get, "www.example.com", proxy: proxy))
      end

      it "should not match when proxy pattern is a regexp not matching the proxy URI" do
        proxy = {"host" => "proxy.example.com", "port" => 8080}
        expect(WebMock::RequestPattern.new(:get, "www.example.com", proxy: /other-proxy/)).
          not_to match(WebMock::RequestSignature.new(:get, "www.example.com", proxy: proxy))
      end

      it "should match when proxy pattern is nil and request has no proxy" do
        expect(WebMock::RequestPattern.new(:get, "www.example.com", proxy: nil)).
          to match(WebMock::RequestSignature.new(:get, "www.example.com", proxy: nil))
      end

      it "should not match when proxy pattern is nil but request has a proxy" do
        proxy = {"host" => "proxy.example.com", "port" => 8080}
        expect(WebMock::RequestPattern.new(:get, "www.example.com", proxy: nil)).
          not_to match(WebMock::RequestSignature.new(:get, "www.example.com", proxy: proxy))
      end

      it "should match any request when no proxy pattern is specified" do
        proxy = {"host" => "proxy.example.com", "port" => 8080}
        expect(WebMock::RequestPattern.new(:get, "www.example.com")).
          to match(WebMock::RequestSignature.new(:get, "www.example.com", proxy: proxy))
      end

      it "should match request without proxy when no proxy pattern is specified" do
        expect(WebMock::RequestPattern.new(:get, "www.example.com")).
          to match(WebMock::RequestSignature.new(:get, "www.example.com"))
      end

      it "should match when proxy pattern uses symbol keys" do
        proxy = {"host" => "proxy.example.com", "port" => 8080}
        expect(WebMock::RequestPattern.new(:get, "www.example.com", proxy: {host: "proxy.example.com", port: 8080})).
          to match(WebMock::RequestSignature.new(:get, "www.example.com", proxy: proxy))
      end
    end

  end


end
