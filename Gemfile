source 'https://rubygems.org/'

gemspec

# Ruby 4.1 removed the RData API used by Patron before 0.14.0 and EventMachine 1.2.7.
if RUBY_ENGINE == 'ruby' && Gem.ruby_version >= Gem::Version.new('4.1')
  gem 'patron', '>= 0.14.0'
  # Use EventMachine's upstream fix until it ships in a release.
  gem 'eventmachine', git: 'https://github.com/eventmachine/eventmachine.git',
                      ref: '79f05e4c2853167c4f70fe39c1a9555ff04cf5f1'
end

# FIXME: This is a workaround to resolve the following error in Ruby 3.5:
#
# /home/runner/work/webmock/webmock/vendor/bundle/ruby/3.5.0+0/gems/ethon-0.16.0/lib/ethon.rb:2:
# warning: logger was loaded from the standard library, but is not part of the default gems starting from Ruby 3.5.0.
#
# It can likely be removed once `ethon`, which is a dependency of `typhoeus`, manages its `logger` dependency.
gem 'logger'
gem 'ostruct'
gem 'rake'

platforms :jruby do
  gem 'jruby-openssl'
  gem 'base64'
end
