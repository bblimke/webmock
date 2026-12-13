# frozen_string_literal: true

# This code is entierly copied from VCR (http://github.com/myronmarston/vcr) by courtesy of Myron Marston

# A Net::HTTP response that has already been read raises an IOError when #read_body
# is called with a destination string or block.
#
# This causes a problem when VCR records a response--it reads the body before yielding
# the response, and if the code that is consuming the HTTP requests uses #read_body, it
# can cause an error.
#
# This is a bit of a hack, but it allows a Net::HTTP response to be "re-read"
# after it has aleady been read.  This attemps to preserve the behavior of
# #read_body, acting just as if it had never been read.


module Net
  module WebMockHTTPResponse
    def body=(body)
      @webmock_body_chunks = nil
      super
    end

    def read_body(dest = nil, &block)
      if defined?(@__read_body_previously_called) && @__read_body_previously_called
        return super
      end
      if dest.nil? && block.nil?
        webmock_apply_body_encoding
        return @body
      end
      raise ArgumentError.new("both arg and block given for HTTP method") if dest && block
      return nil if @body.nil? && !@webmock_body_chunks

      webmock_decode_content
      dest ||= ::Net::ReadAdapter.new(block)
      if @webmock_body_chunks
        @webmock_body_chunks.each { |chunk| dest << chunk.dup }
      else
        dest << @body
      end
      @body = dest
      webmock_apply_body_encoding
      @body
    ensure
      # allow subsequent calls to #read_body to proceed as normal, without our hack...
      @__read_body_previously_called = true
      @webmock_body_chunks = nil if @body
    end

    private

    # Let Net::HTTP decide whether to decode and update the headers. A stub
    # has no socket, so feed its bytes directly to the inflater's adapter.
    def webmock_decode_content
      return if defined?(@__body_encoding_applied) && @__body_encoding_applied
      return unless decode_content && self['content-encoding']

      inflater do |io|
        next unless io
        decoded = +''.b
        adapter = io.inflate_adapter(decoded)
        (@webmock_body_chunks || [@body]).each { |chunk| adapter << chunk.dup }
        @webmock_body_chunks = nil
        @body = decoded
      end
    end

    # Net::HTTPResponse#read_body applies the encoding set with #body_encoding=
    # (or Net::HTTP#response_body_encoding=) once, to the body it reads, which
    # happens in the request block or right after it. A stubbed body is set
    # without reading, so apply the encoding the first time the body is read
    # or when the request block returns, and ignore later changes to it.
    def webmock_apply_body_encoding
      webmock_decode_content
      @body = @webmock_body_chunks.join('').force_encoding(Encoding::BINARY) if @webmock_body_chunks && @body.nil?
      return if defined?(@__body_encoding_applied) && @__body_encoding_applied
      @__body_encoding_applied = true

      encoding = defined?(@body_encoding) && @body_encoding
      # A frozen body was assigned in the request block, which Net::HTTP
      # would replace with the body it reads, so leave it as it is
      return unless encoding && @body.is_a?(String) && !@body.frozen?

      # Net::HTTP detects the encoding from the bytes it read
      encoding = detect_encoding(@body.b) unless encoding.is_a?(Encoding)
      @body.force_encoding(encoding) if encoding
    end
  end
end

