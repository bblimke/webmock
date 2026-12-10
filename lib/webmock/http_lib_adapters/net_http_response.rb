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
      if @__read_body_previously_called
        return super
      end
      dest = procdest(dest, block) if dest || block
      @__read_body_previously_called = true
      webmock_read_body(dest)
    ensure
      @webmock_body_chunks = nil if @body && @__read_body_previously_called
    end

    private

    def webmock_reading_body(&block)
      block.call(self) if block
      webmock_read_body
      self
    ensure
      @socket = nil
    end

    def webmock_read_body(dest = nil)
      if @webmock_pending_content_decoding
        @webmock_pending_content_decoding = false
        webmock_prepare_content_decoding
      end

      if !@read
        # Use Net::HTTP's reader for framing, inflation and partial reads.
        stream_check
        dest ||= +''.b
        read_body_0(dest)
        @body = dest
        @read = true
        @socket = nil
      elsif dest && (@body || @webmock_body_chunks)
        if @webmock_body_chunks
          @webmock_body_chunks.each { |chunk| dest << chunk.dup }
        else
          dest << @body
        end
        @body = dest
        @webmock_body_chunks = nil
      elsif @webmock_body_chunks && @body.nil?
        @body = @webmock_body_chunks.join('').force_encoding(Encoding::BINARY)
      end
      webmock_apply_body_encoding
      @body
    end

    def webmock_prepare_content_decoding
      return unless Net::HTTP::HAVE_ZLIB && decode_content && !self['content-range']

      case self['content-encoding']&.downcase
      when 'gzip', 'x-gzip', 'deflate'
        @socket = Net::BufferedIO.new(EncodedBodyIO.new(@webmock_body_chunks || [@body], chunked?))
        @webmock_body_chunks = @body = nil
        @read = false
        @body_exist = true
        @__body_encoding_applied = false
      when 'identity', 'none'
        delete 'content-encoding'
      end
    end

    # Feed the encoded entity to Net::BufferedIO without joining all chunks.
    # WebMock stores payload bytes, so restore HTTP chunk framing when requested.
    class EncodedBodyIO < StringIO
      def initialize(chunks, chunked)
        super(''.b)
        @segments = Enumerator.new do |segments|
          chunks.each do |chunk|
            next if chunk.empty?
            segments << "#{chunk.bytesize.to_s(16)}\r\n" if chunked
            segments << chunk
            segments << "\r\n" if chunked
          end
          segments << "0\r\n\r\n" if chunked
        end
      end

      def read_nonblock(length, dest = nil, exception: true)
        self.string = @segments.next while eof?
        super
      rescue StopIteration
        raise EOFError if exception
        nil
      end
    end
    private_constant :EncodedBodyIO

    # Net::HTTPResponse#read_body applies the encoding set with #body_encoding=
    # (or Net::HTTP#response_body_encoding=) once, to the body it reads, which
    # happens in the request block or right after it. A stubbed body is set
    # without reading, so apply the encoding the first time the body is read
    # or when the request block returns, and ignore later changes to it.
    def webmock_apply_body_encoding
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

