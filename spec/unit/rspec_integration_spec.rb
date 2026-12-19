require 'spec_helper'
require 'open3'
require 'rbconfig'
require 'tmpdir'

describe "the RSpec integration" do
  it "intercepts a subclass defined during boot, and enables and disables WebMock for each suite" do
    script = <<~'SCRIPT'
      require 'net/http'
      original_http = Net::HTTP
      require 'webmock/rspec'
      boot_client = Class.new(Net::HTTP)
      url = URI('http://127.0.0.1:1/orders')
      WebMock.stub_request(:get, url).to_return(body: 'boot')
      abort 'boot request missed its stub' unless boot_client.get(url) == 'boot'

      examples_run = 0
      2.times do |index|
        RSpec.describe 'an application using a Net::HTTP subclass' do
          it 'intercepts requests' do
            stub_request(:get, url).to_return(body: 'orders')
            expect(boot_client.get(url)).to eq('orders')
            examples_run += 1
          end
        end
        exit 1 unless RSpec::Core::Runner.run(['--options', File::NULL]).zero?
        abort 'RSpec skipped the example' unless examples_run == index + 1
        abort 'WebMock still enabled after the suite' unless Net::HTTP.equal?(original_http)
        RSpec.clear_examples
      end
    SCRIPT

    lib = File.expand_path('../../lib', __dir__)
    Dir.mktmpdir do |dir|
      output, errors, status = Open3.capture3({'SPEC_OPTS' => nil}, RbConfig.ruby, '-I', lib, '-e', script, chdir: dir)
      expect(status).to be_success, output + errors
    end
  end
end
