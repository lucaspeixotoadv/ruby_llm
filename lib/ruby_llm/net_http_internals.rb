# frozen_string_literal: true

module RubyLLM
  # Everything `HttpConnectionPool` and `PooledNetHttpAdapter` read or set
  # inside Net::HTTP, which exposes none of it.
  module NetHttpInternals
    # Notes whether anything was read from a socket. Net::HTTP reads the
    # response only through `read_nonblock`.
    module ResponseWatch
      attr_accessor :response_started

      def read_nonblock(*args, **options)
        result = super
        self.response_started = true if result.is_a?(String)
        result
      end
    end

    module_function

    def socket(http)
      http.instance_variable_get(:@socket)
    end

    # The network socket of an open connection. Nil when there is none to keep,
    # because Net::HTTP closed it or because what stands in its place has no
    # descriptor behind it.
    def io(http)
      socket = socket(http)
      return unless http.started? && socket && !socket.closed? && socket.io.respond_to?(:to_io)

      socket.io
    end

    # Whether bytes were read past the end of the last response.
    def leftover?(http)
      socket(http).send(:rbuf_size).positive?
    end

    # Before sending on a connection that answered before, Net::HTTP compares
    # its idle time with `keep_alive_timeout` and looks for a close with
    # `eof?`, which in some versions blocks with no timeout on a pending TLS
    # record. It does so only when it knows when that answer came.
    def forget_last_response(http)
      http.instance_variable_set(:@last_communicated, nil)
    end

    # The socket of the connection, noting from now on whether it is read from.
    def watch_response(http)
      io = io(http)
      io.extend(ResponseWatch)
      io.response_started = false
      io
    end
  end
end
