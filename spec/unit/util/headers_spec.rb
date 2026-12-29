require 'spec_helper'

describe WebMock::Util::Headers do

  it "should decode_userinfo_from_header handles basic auth" do
    authorization_header = "Basic dXNlcm5hbWU6c2VjcmV0"
    userinfo = WebMock::Util::Headers.decode_userinfo_from_header(authorization_header)
    expect(userinfo).to eq("username:secret")
  end

  it "keeps literal underscores distinct from symbol shorthand in response headers" do
    headers = {"set_cookie" => "literal", set_cookie: ["z=1", "a=2"]}
    expect(described_class.normalize_response_headers(headers)).
      to eq("Set_Cookie" => "literal", "Set-Cookie" => ["z=1", "a=2"])
  end

  it "keeps values of the same header given under different spellings" do
    headers = {"Accept" => "text/html", "accept" => "application/json"}
    expect(described_class.normalize_headers(headers)).
      to eq("Accept" => ["application/json", "text/html"])
    expect(described_class.normalize_headers({"X-Foo" => ["a"], "x-foo" => "b"})).
      to eq("X-Foo" => ["a", "b"])
  end

  it "keeps response cookie order across different spellings" do
    headers = {"Set-Cookie" => ["z=1"], "set-cookie" => "a=2"}
    expect(described_class.normalize_response_headers(headers)).
      to eq("Set-Cookie" => ["z=1", "a=2"])
  end

  describe "sorted_headers_string" do

    it "should return nice string for hash with string values" do
      expect(WebMock::Util::Headers.sorted_headers_string({"a" => "b"})).to eq("{'A'=>'b'}")
    end

    it "should return nice string for hash with array values" do
      expect(WebMock::Util::Headers.sorted_headers_string({"a" => ["b", "c"]})).to eq("{'A'=>['b', 'c']}")
    end

    it "should return nice string for hash with array values and string values" do
      expect(WebMock::Util::Headers.sorted_headers_string({"a" => ["b", "c"], "d" => "e"})).to eq("{'A'=>['b', 'c'], 'D'=>'e'}")
    end


  end

end
