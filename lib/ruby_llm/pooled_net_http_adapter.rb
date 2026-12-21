# frozen_string_literal: true

require 'faraday'
require 'faraday/net_http'
require 'openssl'

module RubyLLM
  # Faraday's Net::HTTP adapter with the connections kept open in
  # `HttpConnectionPool`. Only how a connection is obtained and given back
  # changes: TLS, timeouts, chunked reading and error mapping are the parent's,
  # which is why this overrides just `connection`, the object every version of
  # the adapter calls `start` on.
  class PooledNetHttpAdapter < Faraday::Adapter::NetHttp
    # What a connection that the server closed raises.
    CLOSED_CONNECTION_ERRORS = [EOFError, Errno::ECONNRESET, Errno::EPIPE, OpenSSL::SSL::SSLError].freeze

    # What of the TLS setup the handshake depends on, read from the Net::HTTP
    # the parent configured.
    TLS_SETTINGS = %i[
      verify_mode verify_hostname verify_depth ca_file ca_path ssl_version min_version max_version ciphers
      cert key extra_chain_cert
    ].freeze

    # OpenSSL 3 reports a TCP close without close_notify this way. Ruby gives
    # it no class of its own, and every other SSLError is a real failure.
    TLS_CLOSED_MESSAGE = 'unexpected eof while reading'

    # One request's use of a connection, in place of the Net::HTTP that the
    # parent adapter would start and finish around it.
    class Lease
      def initialize(pool, destination, fresh, body, idle_seconds)
        @pool = pool
        @destination = destination
        @fresh = fresh
        @body = body
        @idle_seconds = idle_seconds
      end

      # A server may close an idle connection at the very instant the request
      # is sent on it. The request is then sent again, once, on a new
      # connection, and only when the connection was a reused one, not a byte
      # of the response arrived and the error says it was closed. A timeout is
      # never repeated, nor is a response that began.
      #
      # This is below `faraday-retry` and apart from `max_retries`: that budget
      # is about failed requests, this is about a connection that was already
      # dead. A repeat goes on a new connection, so it never leads to another
      # repeat, and each attempt of `faraday-retry` sends at most twice.
      def start(&)
        pooled = @pool.checkout(@destination)
        return use(@fresh, &) unless pooled

        position = @body.pos if @body.respond_to?(:pos)
        io = NetHttpInternals.watch_response(pooled)
        begin
          use(prepare(pooled), &)
        rescue *CLOSED_CONNECTION_ERRORS => e
          raise unless dropped?(e, io) && rewind_body?(position)

          use(@fresh, &)
        end
      end

      private

      def use(http)
        completed = false
        http.start unless http.started?
        result = yield http
        completed = true
        result
      ensure
        # Not a `rescue`, so that `throw`, `break` and `Thread#raise` close the
        # connection too: whatever is left of a response must not reach the
        # next request.
        completed ? @pool.checkin(@destination, http, @idle_seconds) : @pool.discard(http)
      end

      # The timeouts belong to the request. `@fresh` was configured for this
      # one, with Net::HTTP's default for what it does not set.
      def prepare(http)
        http.open_timeout = @fresh.open_timeout
        http.read_timeout = @fresh.read_timeout
        http.write_timeout = @fresh.write_timeout
        http
      end

      def dropped?(error, io)
        return false if error.is_a?(OpenSSL::SSL::SSLError) && !error.message.include?(TLS_CLOSED_MESSAGE)

        !io.response_started
      end

      # Puts the body back where the first attempt found it. A stream that
      # cannot go back is not sent twice.
      def rewind_body?(position)
        return true unless @body.respond_to?(:read)

        if position
          @body.pos = position
        elsif @body.respond_to?(:rewind)
          @body.rewind
        else
          return false
        end
        true
      end
    end

    def initialize(app = nil, opts = {}, &)
      @idle_seconds = opts.fetch(:idle_seconds)
      super(app, opts.except(:idle_seconds), &)
    end

    def connection(env)
      return super unless block_given?

      http = build_connection(env)
      yield Lease.new(HttpConnectionPool.instance, destination(env, http), http, env[:body], @idle_seconds)
    end

    private

    # What two requests must share to use one connection: where it goes,
    # through which proxy, and how TLS is set up. Faraday's own options do not
    # serve as the latter, since the same setup is spelled in more than one way
    # (some versions fill in `verify: true` after the first request). A
    # certificate store counts only when one was given, because the adapter's
    # default store is another object in each instance.
    def destination(env, http)
      url = env[:url]
      proxy = env[:request][:proxy]
      [
        url.scheme, url.hostname, url.port,
        proxy && [proxy[:uri].to_s, proxy[:user], proxy[:password]],
        url.scheme == 'https' ? tls_setup(env, http) : nil
      ]
    end

    def tls_setup(env, http)
      TLS_SETTINGS.map { |name| http.public_send(name) } << env[:ssl]&.[](:cert_store)
    end
  end
end
