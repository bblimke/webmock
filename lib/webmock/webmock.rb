# frozen_string_literal: true

module WebMock

  def self.included(clazz)
    WebMock::Deprecation.warning("include WebMock is deprecated. Please include WebMock::API instead")
    if clazz.instance_methods.map(&:to_s).include?('request')
      warn "WebMock#request was not included in #{clazz} to avoid name collision"
    else
      clazz.class_eval do
        def request(method, uri)
          WebMock::Deprecation.warning("WebMock#request is deprecated. Please use WebMock::API#a_request method instead")
          WebMock.a_request(method, uri)
        end
      end
    end
  end

  include WebMock::API
  extend WebMock::API

  class << self
    alias :request :a_request
  end

  def self.version
    VERSION
  end

  def self.disable!(options = {})
    except = [options[:except]].flatten.compact
    HttpLibAdapterRegistry.instance.each_adapter do |name, adapter|
      adapter.enable!
      adapter.disable! unless except.include?(name)
    end
  end

  def self.enable!(options = {})
    except = [options[:except]].flatten.compact
    HttpLibAdapterRegistry.instance.each_adapter do |name, adapter|
      adapter.disable!
      adapter.enable! unless except.include?(name)
    end
  end

  def self.allow_net_connect!(options = {}, &block)
    return restoring_net_connect_settings { allow_net_connect!(options); block.call } if block

    Config.instance.allow_net_connect = true
    Config.instance.disallow = options[:disallow]
    Config.instance.net_http_connect_on_start = options[:net_http_connect_on_start]
  end

  def self.disable_net_connect!(options = {}, &block)
    return restoring_net_connect_settings { disable_net_connect!(options); block.call } if block

    Config.instance.allow_net_connect = false
    Config.instance.disallow = nil
    Config.instance.allow_localhost = options[:allow_localhost]
    Config.instance.allow = options[:allow]
    Config.instance.net_http_connect_on_start = options[:net_http_connect_on_start]
  end

  NET_CONNECT_SETTINGS = %i[allow_net_connect allow_localhost allow disallow net_http_connect_on_start].freeze
  private_constant :NET_CONNECT_SETTINGS

  # Runs the block, then puts back the net connect settings from before it,
  # even if the block raises. Settings assigned inside the block are undone.
  # An allow list changed in place stays changed, and blocks overlapping in
  # different threads can restore each other's settings in the wrong order.
  def self.restoring_net_connect_settings
    saved = NET_CONNECT_SETTINGS.map { |name| [name, Config.instance.public_send(name)] }
    begin
      yield
    ensure
      saved.each { |name, value| Config.instance.public_send(:"#{name}=", value) }
    end
  end
  private_class_method :restoring_net_connect_settings

  class << self
    alias :enable_net_connect!   :allow_net_connect!
    alias :disallow_net_connect! :disable_net_connect!
  end

  # Adapters have the headers, but integrations such as VCR wrap the
  # URI-only predicate and may forward neither a second argument nor a block.
  def self.net_connect_allowed_for_request?(request)
    previous = Thread.current[:webmock_net_connect_request]
    Thread.current[:webmock_net_connect_request] = request
    net_connect_allowed?(request.uri)
  ensure
    Thread.current[:webmock_net_connect_request] = previous
  end

  def self.net_connect_allowed?(uri = nil)
    request = Thread.current[:webmock_net_connect_request]
    request = nil unless request && request.uri.equal?(uri)
    net_connect_allowed_by_settings?(uri, request)
  end

  # Whether WebMock's own settings allow a real connection. VCR, for one,
  # redefines net_connect_allowed? to allow every request and decides each
  # one in a global stub, so a connection that no stub sees, such as one
  # taken from an async-http connection pool, is checked with this.
  def self.net_connect_allowed_by_settings?(uri = nil, request = nil)
    return !!Config.instance.allow_net_connect if uri.nil?

    if Config.instance.allow_net_connect
      disallow = Config.instance.disallow
      !disallow || !net_connect_explicit_allowed?(disallow, WebMock::Util::URI.normalize_uri(uri), request)
    else
      uri = WebMock::Util::URI.normalize_uri(uri) if uri.is_a?(String)
      Config.instance.allow_localhost && WebMock::Util::URI.is_uri_localhost?(uri) ||
        Config.instance.allow && net_connect_explicit_allowed?(Config.instance.allow, uri, request)
    end
  end

  def self.net_http_connect_on_start?(uri)
    allowed = Config.instance.net_http_connect_on_start
    return false unless allowed
    return false if net_connect_explicit_allowed?(Config.instance.disallow, uri)
    allowed.equal?(true) || net_connect_explicit_allowed?(allowed, uri)
  end

  def self.net_connect_explicit_allowed?(allowed, uri = nil, request = nil)
    case allowed
    when :selenium
      !request.nil? && request.selenium_user_agent?
    when Array
      allowed.any? { |allowed_item| net_connect_explicit_allowed?(allowed_item, uri, request) }
    when Regexp
      allowed.match?(uri.to_s) ||
      (uri.port == uri.default_port && allowed.match?(uri.omit(:port).to_s))
    when String
      # Host names are case insensitive. casecmp folds ASCII letters only,
      # unlike casecmp?, which would also equate "straße" and "strasse".
      (uri.host && allowed.casecmp(uri.host) == 0) ||
      allowed.casecmp("#{uri.host}:#{uri.port}") == 0 ||
      net_connect_allowed_url?(allowed, uri)
    else
      if allowed.respond_to?(:call)
        allowed.call(uri)
      end
    end
  end

  def self.net_connect_allowed_url?(allowed, uri)
    return false unless allowed.match?(%r{\Ahttps?://}i)

    # Normalization turns an empty path into "/", so check the original URL.
    allowed_uri = Addressable::URI.parse(allowed)
    allow_any_path = allowed_uri.path.empty? && allowed_uri.query.nil?

    # Connection URIs have no request path to match yet.
    return false if uri.path.empty? && !allowed_uri.path.empty?

    allowed_uri = WebMock::Util::URI.normalize_uri(allowed_uri)
    request_uri = WebMock::Util::URI.normalize_uri(uri)

    return false unless allowed_uri.origin == request_uri.origin
    return true if allow_any_path

    allowed_uri.path == request_uri.path && allowed_uri.query == request_uri.query
  rescue Addressable::URI::InvalidURIError
    false
  end
  private_class_method :net_connect_allowed_url?

  def self.show_body_diff!
    Config.instance.show_body_diff = true
  end

  def self.hide_body_diff!
    Config.instance.show_body_diff = false
  end

  def self.show_body_diff?
    Config.instance.show_body_diff
  end

  def self.hide_stubbing_instructions!
    Config.instance.show_stubbing_instructions = false
  end

  def self.show_stubbing_instructions!
    Config.instance.show_stubbing_instructions = true
  end

  def self.show_stubbing_instructions?
    Config.instance.show_stubbing_instructions
  end

  def self.reset!
    WebMock::RequestRegistry.instance.reset!
    WebMock::StubRegistry.instance.reset!
  end

  def self.reset_webmock
    WebMock::Deprecation.warning("WebMock.reset_webmock is deprecated. Please use WebMock.reset! method instead")
    reset!
  end

  def self.reset_callbacks
    WebMock::CallbackRegistry.reset
  end

  def self.after_request(options={}, &block)
    WebMock::CallbackRegistry.add_callback(options, block)
  end

  def self.registered_request?(request_signature)
    WebMock::StubRegistry.instance.registered_request?(request_signature)
  end

  def self.print_executed_requests
    puts WebMock::RequestExecutionVerifier.executed_requests_message
  end

  def self.globally_stub_request(order = :before_local_stubs, &block)
    WebMock::StubRegistry.instance.register_global_stub(order, &block)
  end

  %w(
    allow_net_connect!
    disable_net_connect!
    net_connect_allowed?
    reset_webmock
    reset_callbacks
    after_request
    registered_request?
  ).each do |method|
    self.class_eval(%Q(
                      def #{method}(*args, &block)
                        WebMock::Deprecation.warning("WebMock##{method} instance method is deprecated. Please use WebMock.#{method} class method instead")
                        WebMock.#{method}(*args, &block)
                          end
    ))
  end
end
