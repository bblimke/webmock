require 'spec_helper'

describe WebMock::Util::QueryMapper do
  subject { described_class }

  context '#query_to_values' do
    it 'should raise on invalid notation' do
      query = 'a=&b=c'
      expect { subject.query_to_values(query, {notation: 'foo'}) }.to raise_error(
        ArgumentError,
        'Invalid notation. Must be one of: [:flat, :dot, :subscript, :flat_array].'
      )
    end

    it 'should parse hash queries' do
      # {"one" => {"two" => {"three" => ["four", "five"]}}}
      query = 'one%5Btwo%5D%5Bthree%5D%5B%5D=four&one%5Btwo%5D%5Bthree%5D%5B%5D=five'
      hsh = subject.query_to_values(query)
      expect(hsh['one']['two']['three']).to eq(%w(four five))
    end

    it 'keeps a UTF-8 parent shared by text and binary keys in dot notation' do
      fields = subject.query_to_values('%C3%A9.name=text&%C3%A9.%FF=bytes', notation: :dot)
      expect(fields).to eq({"é" => {"name" => "text", "\xFF".b => "bytes"}})
    end

    it 'treats a repeated name as mixed when it also has a binary subkey' do
      expect(subject.query_to_values('a[b]=3&a=1&a=2')).to eq({"a" => "2"})
      expect(subject.query_to_values('%C3%A9[%FF]=3&%C3%A9=1&%C3%A9=2')).to eq({"é" => "2"})
    end

    it 'should parse one nil value queries' do
      # {'a' => nil, 'b' => 'c'}
      query = 'a=&b=c'
      hsh = subject.query_to_values(query)
      expect(hsh['a']).to be_empty
      expect(hsh['b']).to eq('c')
    end

    it 'should parse array queries' do
      # {"one" => ["foo", "bar"]}
      query = 'one%5B%5D=foo&one%5B%5D=bar'
      hsh = subject.query_to_values(query)
      expect(hsh['one']).to eq(%w(foo bar))
    end

    it 'decodes + as a space in keys as well as values' do
      expect(subject.query_to_values('a+b=c+d')).to eq({'a b' => 'c d'})
      expect(subject.query_to_values('a%2Bb=c%2Bd')).to eq({'a+b' => 'c+d'})
    end

    it 'should parse string queries' do
      # {"one" => "two", "three" => "four"}
      query = 'one=two&three=four'
      hsh = subject.query_to_values(query)
      expect(hsh).to  eq({'one' => 'two', 'three' => 'four'})
    end

    it 'should parse nested queries' do
      # [{"b"=>[{"c"=>[{"d"=>["1", {"e"=>"2"}]}]}]}]
      query = 'a%5B%5D%5Bb%5D%5B%5D%5Bc%5D%5B%5D%5Bd%5D%5B%5D=1&a%5B%5D%5Bb%5D%5B%5D%5Bc%5D%5B%5D%5Bd%5D%5B%5D%5Be%5D=2'
      hsh = subject.query_to_values(query)
      expect(hsh['a'][0]['b'][0]['c'][0]['d'][0]).to eq('1')
      expect(hsh['a'][0]['b'][0]['c'][0]['d'][1]['e']).to eq('2')
    end

    it "should parse nested repeated correctly" do
      query = "a[][b][]=one&a[][b][]=two"
      hsh = subject.query_to_values(query)
      expect(hsh['a']).to be_a(Array)
      expect(hsh['a'][0]).to eq({"b" => ['one']})
      expect(hsh['a'][1]).to eq({"b" => ['two']})
    end

    it "should parse nested non-repeated correctly" do
      query = "a[][b][]=one&a[][c][]=two"
      hsh = subject.query_to_values(query)
      expect(hsh['a']).to be_a(Array)
      expect(hsh['a'][0]['b']).to eq(['one'])
      expect(hsh['a'][0]['c']).to eq(['two'])
    end

    it "should start a new hash in an array when a nested key repeats" do
      query = "items[][address][city]=X&items[][address][city]=Y"
      hsh = subject.query_to_values(query)
      expect(hsh['items']).to eq([{"address" => {"city" => "X"}}, {"address" => {"city" => "Y"}}])
    end

    it "should add a new nested key to the last hash in an array" do
      query = "a[][b]=1&a[][c][d]=2&a[][b]=3&a[][c][d]=4"
      hsh = subject.query_to_values(query)
      expect(hsh['a']).to eq([{"b" => "1", "c" => {"d" => "2"}}, {"b" => "3", "c" => {"d" => "4"}}])
    end

    it "should not raise when a nested key names a value of an earlier hash in an array" do
      query = "a[][c]=1&a[][b][c]=2&a[][b][c]=3&a[][c][b]=4"
      hsh = subject.query_to_values(query)
      expect(hsh['a']).to eq([{"c" => "1", "b" => {"c" => "2"}}, {"b" => {"c" => "3"}, "c" => {"b" => "4"}}])
    end

    it "should start a new hash in an array when a nested key runs into a value" do
      expect(subject.query_to_values("a[][b]=1&a[][b][c]=2")['a']).to eq([{"b" => "1"}, {"b" => {"c" => "2"}}])
      expect(subject.query_to_values("a[][b][c]=1&a[][b][c][]=2")['a']).to eq([{"b" => {"c" => "1"}}, {"b" => {"c" => ["2"]}}])
    end

    it "should not join a value and a [] value of the same key into one string" do
      expect(subject.query_to_values("a[c]=1&a[c][]=2")).to eq({"a" => {"c" => ["1", "2"]}})
    end

    it "should not raise when a [] key runs into a value that contains its name" do
      expect(subject.query_to_values("x=5&x[5][]=1")).to eq({"x" => "5"})
    end

    it "should keep plain values between hashes of an array in order" do
      expect(subject.query_to_values("a[][b]=1&a[]=x&a[][c]=2")['a']).to eq([{"b" => "1"}, "x", {"c" => "2"}])
    end

    it "should parse indexed hashes nested in an array" do
      query = "a[][b][0][c]=1&a[][b][1][c]=2"
      hsh = subject.query_to_values(query)
      expect(hsh['a']).to eq([{"b" => [{"c" => "1"}, {"c" => "2"}]}])
    end

    it "should keep a parameter without a name" do
      [:subscript, :dot].each do |notation|
        expect(subject.query_to_values("a=1&=2", notation: notation)).to eq({"a" => "1", "" => "2"})
      end
    end

    it 'should not attempt to mutate its query argument' do
      query = "a=foo".freeze
      hsh = subject.query_to_values(query)
      expect(hsh['a']).to eq('foo')
    end

    it "should keep indexed array values in numeric order" do
      query = (0..11).map { |i| "a[#{i}]=v#{i}" }.join("&")
      hsh = subject.query_to_values(query)
      expect(hsh['a']).to eq((0..11).map { |i| "v#{i}" })
    end

    it "should keep indexed nested hashes in numeric order" do
      query = (0..10).map { |i| "a[#{i}][b]=v#{i}" }.join("&")
      hsh = subject.query_to_values(query)
      expect(hsh['a']).to eq((0..10).map { |i| {'b' => "v#{i}"} })
    end

    it "should order indexes with leading zeros the same way whatever their order in the query" do
      expect(subject.query_to_values("a[1]=y&a[01]=x")['a']).to eq(["x", "y"])
      expect(subject.query_to_values("a[01]=x&a[1]=y")['a']).to eq(["x", "y"])
    end

    it "keeps explicit indexes as hash keys with preserve_indexes" do
      expect(subject.query_to_values("street[0]=foo&street[1]=bar", preserve_indexes: true))
        .to eq({"street" => {"0" => "foo", "1" => "bar"}})
      expect(subject.query_to_values("a[b][1]=y&a[b][0]=x", preserve_indexes: true))
        .to eq({"a" => {"b" => {"1" => "y", "0" => "x"}}})
      expect(subject.query_to_values("street[]=foo&street[]=bar", preserve_indexes: true))
        .to eq({"street" => ["foo", "bar"]})
    end

    it "still collapses explicit indexes to an array without preserve_indexes" do
      expect(subject.query_to_values("street[0]=foo&street[1]=bar"))
        .to eq({"street" => ["foo", "bar"]})
    end

    it "should keep a hash when a key only has digits on one of its lines" do
      hsh = subject.query_to_values("a[x%0A1]=foo&a[2]=bar")
      expect(hsh['a']).to eq({"x\n1" => "foo", "2" => "bar"})
    end

    it "should parse hash query with key starting with non word character" do
      query = "a[$in]=1".freeze
      hsh = subject.query_to_values(query)
      expect(hsh).to eql({'a' => {'$in' => '1'}})
    end
  end

  context '#to_query' do
    it 'should transform nil value' do
      expect(subject.to_query('a', nil)).to eq('a')
    end
    it 'should transform string value' do
      expect(subject.to_query('a', 'b')).to eq('a=b')
    end
    it 'should transform hash value' do
      expect(subject.to_query('a', {'key' => 'value'})).to eq('a[key]=value')
    end
    it 'should transform hash value with keys that are symbols' do
      expect(subject.to_query('a', {key: 'value'})).to eq('a[key]=value')
    end
    it 'should transform array value' do
      expect(subject.to_query('a', ['b', 'c'])).to eq('a[0]=b&a[1]=c')
    end
    it 'should transform boolean values' do
      expect(subject.to_query('a', true)).to eq('a=true')
      expect(subject.to_query('a', false)).to eq('a=false')
    end
  end

  context '#values_to_query' do
    it 'converts values to a query string' do
      query = "key=value&other_key=other_value"
      values = [['key','value'],['other_key','other_value']]
      expect(subject.values_to_query values).to eq query
    end

    it 'converts values with missing keys to a query string' do
      query = "=value"
      values = { '' => 'value' }
      expect(subject.values_to_query values).to eq query
    end

    it 'converts values with nil keys to a query string' do
      query = "=value"
      values = { nil => 'value' }
      expect(subject.values_to_query values).to eq query
    end
  end

  it 'converts array values, vice versa' do
    query = "one%5B%5D=1&one%5B%5D=2" # one[]=1&one[]=2
    values = {"one" => ["1","2"]}
    expect(subject.values_to_query values).to eq query
    expect(subject.query_to_values query).to eq values
  end

  it 'converts hash values, vice versa' do
    query = "one%5Ba%5D=1&one%5Bb%5D=2" # one[a]=1&one[b]=2
    values = {"one" => {"a" => "1", "b" => "2"}}
    expect(subject.values_to_query values).to eq query
    expect(subject.query_to_values query).to eq values
  end

  it 'converts complex nested hashes, vice versa' do
    query = "one%5B%5D[foo]=bar&one%5B%5D[zoo]=car" # one[][foo]=bar&one[][zoo]=car
    values = {"one" => [{"foo" => "bar", "zoo" => "car"}]}
    expect(subject.values_to_query values).to eq query
    expect(subject.query_to_values query).to eq values
  end

  it 'converts complex nested array of hashes, vice versa' do
    query = "one%5B%5D[foo]=bar&one%5B%5D[foo]=bar&one%5B%5D[zoo]=car" # one[][foo]=bar&one[][foo]=bar&one[][zoo]=car
    values = {"one" => [{"foo" => "bar"}, {"foo" => "bar", "zoo" => "car"}]}
    expect(subject.values_to_query values).to eq query
    expect(subject.query_to_values query).to eq values
  end

  it 'sorts keys and keeps the order of hashes in an array' do
    values = {"two" => "1", "one" => [{"foo" => "b"}, {"foo" => "a"}]}
    expect(subject.values_to_query values).to eq "one%5B%5D[foo]=b&one%5B%5D[foo]=a&two=1"
  end

  it 'converts an array nested in an array of hashes, vice versa' do
    query = "one%5B%5D[two][0][three]=four" # one[][two][0][three]=four
    values = {"one" => [{"two" => [{"three" => "four"}]}]}
    expect(subject.values_to_query values).to eq query
    expect(subject.query_to_values query).to eq values
  end

  it 'converts arrays nested in several hashes of an array, vice versa' do
    values = {"a" => [{"b" => [{"c" => "1"}]}, {"b" => [{"c" => "2"}, {"c" => "3"}]}]}
    expect(subject.query_to_values(subject.values_to_query(values))).to eq values
  end

  it 'round-trips explicit indexes with preserve_indexes' do
    values = {"street" => {"0" => "foo", "1" => "bar"}}
    query = subject.values_to_query(values)
    expect(query).to eq("street%5B0%5D=foo&street%5B1%5D=bar")
    expect(subject.query_to_values(query, preserve_indexes: true)).to eq(values)
  end

  it 'keeps the order of array values instead of sorting by value' do
    expect(subject.values_to_query({"street" => ["bar", "foo"]}))
      .to eq("street%5B%5D=bar&street%5B%5D=foo")
  end

  it 'converts an empty array to ?' do
    query = "one%5B%5D"
    values = {"one" => []}
    expect(subject.values_to_query values).to eq query
    expect(subject.query_to_values query).to eq values
  end
end
