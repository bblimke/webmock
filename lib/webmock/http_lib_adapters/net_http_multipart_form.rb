# frozen_string_literal: true

require 'securerandom'
require 'stringio'

module WebMock
  module NetHTTPMultipartForm
    # Whether Net::HTTP sends the request's form as multipart/form-data,
    # given as a Hash or an Array of pairs that WebMock can encode too.
    # Another Enumerable may be readable only once.
    def self.form?(request)
      form = request.instance_variable_get(:@body_data)
      (Hash === form || Array === form) && /\Amultipart\/form-data\z/i.match?(request.content_type)
    end

    # Net::HTTP normally chooses the boundary when it writes to the socket.
    # Give this send and its signature one boundary. Reusing the original
    # request still generates a fresh one, as Net::HTTP does.
    def self.with_boundary(request, body)
      return request unless body.nil? && form?(request)
      options = request.instance_variable_get(:@form_option)
      return request if options[:boundary]

      request.clone(freeze: false).tap do |copy|
        copy.instance_variable_set(:@form_option, options.merge(boundary: SecureRandom.urlsafe_base64(40)))
      end
    end

    def self.signature(method, uri, request, form, headers, proxy)
      bytes = body(request, form)
      media_type = request.content_type
      boundary = request.instance_variable_get(:@form_option).fetch(:boundary)
      headers['content-type'] = "#{media_type}; boundary=#{boundary}"
      RequestSignature.new(method, uri, body: bytes, headers: headers, multipart_form_content_type: media_type, proxy: proxy)
    end

    def self.body(request, form)
      restore = []
      readers = {}.compare_by_identity
      parts = form.map do |name, value, options = {}|
        if value.respond_to?(:read)
          value = readers[value] ||= reader_for_encoding(value, restore)
          return unless value
        end
        [name, value, options]
      end

      # Chunk framing belongs to the transport. Ask the native encoder for
      # the multipart bytes only, leaving the outgoing request's headers alone.
      encoder = request.clone(freeze: false)
      encoder.instance_variable_set(:@header, request.to_hash)
      encoder.delete('Transfer-Encoding')
      output = StringIO.new("".b)
      encoder.send(:encode_multipart_form_data, output, parts, request.instance_variable_get(:@form_option))
      output.string
    ensure
      restore.reverse_each(&:call)
    end

    def self.reader_for_encoding(stream, restore)
      reader = Util::UploadBody.supported_reader(stream)
      return unless reader
      # A converting IO may already hold decoded characters in its buffer.
      return if reader.respond_to?(:internal_encoding) && reader.internal_encoding
      if Util::UploadBody.gzip_reader?(reader)
        bytes = Util::UploadBody.read(reader, {})
        return StringIO.new(bytes.force_encoding(reader.external_encoding || Encoding.default_external))
      end

      restore << Util::UploadBody.save_position(reader)
      stream
    end
    private_class_method :body, :reader_for_encoding
  end
end
