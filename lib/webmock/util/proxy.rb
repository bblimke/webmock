# frozen_string_literal: true

require 'uri'

module WebMock
  module Util
    module Proxy
      # libcurl's CURLOPT_PROXYTYPE values. A scheme in the URL takes precedence.
      CURL_SCHEMES = {0 => 'http', 1 => 'http', 2 => 'https', 4 => 'socks4',
                      5 => 'socks5', 6 => 'socks4a', 7 => 'socks5h',
                      http_1_0: 'http', socks5_hostname: 'socks5h'}.freeze

      FIELDS = %w[host port scheme username password].freeze

      def self.fields(hash)
        hash.each_with_object({}) do |(key, value), result|
          key = key.to_s
          key = "username" if key == "user"
          next unless FIELDS.include?(key)
          if String === value
            value = case key
            when "host" then value.delete_prefix("[").delete_suffix("]").downcase
            when "scheme" then value.downcase
            when "port" then value.match?(/\A[0-9]+\z/) ? value.to_i : value.dup
            else value.dup
            end
            value.freeze
          end
          result[key] = value
        end
      end

      def self.parse(value, default_scheme: 'http')
        return if value.nil? || value == ''
        return fields(value) if Hash === value

        url = value.to_s
        url = "#{default_scheme}://#{url}" unless url.include?('://')
        # Split the URL to preserve an omitted port. URI::HTTP would fill it in
        # before the caller can apply its own default (1080 for libcurl).
        scheme, userinfo, host, port = ::URI::RFC3986_PARSER.split(url)
        return {} unless host
        user, password = userinfo.split(':', 2) if userinfo
        port ||= yield(scheme) if block_given?
        fields({scheme: scheme, host: host, port: port,
                username: user && ::URI::DEFAULT_PARSER.unescape(user),
                password: password && ::URI::DEFAULT_PARSER.unescape(password)}.compact)
      rescue ::URI::Error, ArgumentError, EncodingError
        # An HTTP client may accept a proxy spelling URI cannot parse. It
        # still has an explicit proxy, and ordinary stubs should still work.
        {}
      end

      def self.curl(url, options)
        return if url.nil? || url == ''
        options = options.transform_keys { |key| key.to_s == "proxy_type" ? "proxytype" : key.to_s }
        type = options["proxytype"]
        proxy = parse(url, default_scheme: CURL_SCHEMES.fetch(type, type || 'http')) do |scheme|
          options["proxyport"] || (scheme.casecmp?('https') ? 443 : 1080)
        end
        # Credentials in the URL take precedence over CURLOPT_PROXYUSERPWD.
        return proxy unless proxy && proxy["host"] && !proxy.key?("username")

        # curl applies combined and individual credential options in setter order.
        username = password = nil
        options.each do |key, value|
          case key
          when "proxyuserpwd" then username, password = value.to_s.split(':', 2)
          when "proxyusername" then username = value
          when "proxypassword" then password = value
          end
        end
        proxy["username"] = ::URI::DEFAULT_PARSER.unescape(username.to_s) if username
        proxy["password"] = ::URI::DEFAULT_PARSER.unescape(password.to_s) if password
        proxy
      rescue ArgumentError, EncodingError
        # A credential string can be unreadable even when the URL is valid.
        {}
      end

      def self.redacted(proxy)
        proxy.to_h { |key, value| [key, %w[username password].include?(key) ? "[FILTERED]" : value] }
      end

      def self.endpoint(proxy)
        proxy.reject { |key, _| key == 'username' || key == 'password' }
      end

      def self.url(proxy)
        host = proxy.fetch("host")
        host = "[#{host}]" if host.include?(':') && !host.start_with?('[')
        port = proxy["port"]
        "#{proxy.fetch("scheme", "http")}://#{host}#{":#{port}" if port}"
      end
    end
  end
end
