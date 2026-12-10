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
      @webmock_pending_content_decoding = false
      super
    end

    def read_body(dest = nil, &block)
      if defined?(@__read_body_previously_called) && @__read_body_previously_called
        return super
      end
      raise ArgumentError.new("both arg and block given for HTTP method") if dest && block
      return nil if @body.nil? && !@webmock_body_chunks

      webmock_read_body(block ? ::Net::ReadAdapter.new(block) : dest)
    ensure
      # allow subsequent calls to #read_body to proceed as normal, without our hack...
      @__read_body_previously_called = true
      @webmock_body_chunks = nil if @body
    end

    private

    def webmock_read_body(dest = nil)
      if @webmock_pending_content_decoding
        @webmock_pending_content_decoding = false
        # A stub has no socket. Net::HTTP yields its decoder when it would
        # inflate a real response, or the (nil) socket for a plain read.
        inflater do |decoder|
          webmock_copy_body(dest, decoder)
          # Net::HTTP leaves this block early after a length-delimited or
          # chunked read. That affects whether it raises on a missing gzip trailer.
          break if decoder && (chunked? || self['content-length'])
        end
      else
        webmock_copy_body(dest)
      end
      webmock_apply_body_encoding
      @body
    end

    def webmock_copy_body(dest, decoder = nil)
      return unless dest || decoder

      dest ||= +''
      output = decoder ? decoder.inflate_adapter(dest) : dest
      if @webmock_body_chunks
        @webmock_body_chunks.each { |chunk| output << chunk.dup }
      else
        output << @body
      end
      @body = dest
      @webmock_body_chunks = nil
    end

    # Net::HTTPResponse#read_body applies the encoding set with #body_encoding=
    # (or Net::HTTP#response_body_encoding=) once, to the body it reads, which
    # happens in the request block or right after it. A stubbed body is set
    # without reading, so apply the encoding the first time the body is read
    # or when the request block returns, and ignore later changes to it.
    def webmock_apply_body_encoding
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

