# frozen_string_literal: true

require 'stringio'

module WebMock
  module Util
    module UploadBody
      def self.read(stream, headers)
        reader = supported_reader(stream)
        return stream.to_s unless reader

        _, length = headers.find { |name, _| name.to_s.casecmp?('Content-Length') }
        return ''.b if length && length.to_i.zero?

        gzip = gzip_reader?(reader)
        restore = save_position(reader) unless gzip
        body = ''.b
        each_chunk(reader, length&.to_i) { |chunk| body << chunk.b }
        body
      ensure
        restore.call if restore
        # A gzip reader can push back the entire uncompressed string.
        reader.ungetc(body) if gzip && body && !body.empty?
      end

      def self.gzip_reader?(stream)
        defined?(Zlib::GzipReader) && stream.is_a?(Zlib::GzipReader)
      end

      def self.supported_reader(stream)
        owner = read_owner(stream)
        if defined?(Tempfile) && stream.is_a?(Tempfile) && owner == Tempfile.instance_method(:read).owner
          stream = stream.to_io
          owner = read_owner(stream)
        end
        return stream if stream.is_a?(StringIO) && owner == StringIO
        return stream if stream.is_a?(IO) && owner == IO && stream.stat.file?
        if gzip_reader?(stream) && owner == Zlib::GzipReader
          source = stream.to_io
          return stream if source.is_a?(StringIO) || (source.is_a?(IO) && source.stat.file?)
        end
        nil
      end

      # Restore the known file or StringIO after an adapter inspects it.
      def self.save_position(stream)
        if stream.is_a?(StringIO)
          position = stream.pos
          return -> { stream.pos = position }
        end

        stream.read(0) # Flush pending writes.
        prefix = ''.b
        begin
          position = stream.sysseek(0, IO::SEEK_CUR)
        rescue IOError
          # IO#pos discards pushed-back bytes. Drain just the read buffer
          # so it can be restored separately from the descriptor offset.
          prefix << stream.readpartial(16 * 1024)
          retry
        end
        stream.ungetbyte(prefix) unless prefix.empty?
        lambda do
          stream.seek(position)
          stream.ungetbyte(prefix) unless prefix.empty?
        end
      end

      def self.read_owner(stream)
        stream.method(:read).owner
      rescue NameError
        # Some wrappers advertise read through respond_to? and method_missing.
        nil
      end
      private_class_method :read_owner

      def self.each_chunk(stream, length)
        while length.nil? || length > 0
          size = length ? [length, 64 * 1024].min : 64 * 1024
          chunk = stream.read(size)
          break if chunk.nil? || chunk.empty?
          yield chunk
          length -= chunk.bytesize if length
        end
      end
      private_class_method :each_chunk
    end
  end
end
