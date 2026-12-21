# frozen_string_literal: true

require 'net/http'
require 'openssl'

module RubyLLM
  # The idle HTTP connections of this process, grouped by destination (see
  # `PooledNetHttpAdapter`). It knows nothing about accounts or API keys.
  #
  # A connection is in the pool or owned by one request, never both. Nobody
  # waits for one, since a request that finds none opens its own. The one
  # returned last leaves first, so the surplus of a burst ages out. No network
  # I/O happens while the lock is held.
  #
  # The pool belongs to the process that filled it. A forked child starts
  # empty and leaves the parent's sockets alone, because closing a TLS socket
  # there would send a close_notify on the connection both processes share.
  class HttpConnectionPool
    Entry = Struct.new(:http, :expires_at)

    class << self
      attr_reader :instance
    end

    def initialize
      @mutex = Mutex.new
      @idle = {}
      @pid = Process.pid
    end

    # The most recently returned connection to the destination that is still
    # usable, or nil. Whether it is, by its idle time and by its socket, is
    # decided here alone: Net::HTTP does not check it again before sending.
    def checkout(destination)
      loop do
        http = synchronize { @idle[destination]&.pop&.http }
        return if http.nil?

        if quiet?(http)
          NetHttpInternals.forget_last_response(http)
          return http
        end

        discard(http)
      end
    end

    # Takes back a connection whose response was read to the end. It is kept
    # only if both sides left it open.
    def checkin(destination, http, idle_seconds)
      return discard(http) unless reusable?(http)

      synchronize do
        (@idle[destination] ||= []) << Entry.new(http, now + idle_seconds)
      end
    end

    def discard(http)
      http.finish if http.started?
    end

    # Closes every idle connection.
    def clear
      entries = synchronize do
        all = @idle.values.flatten
        @idle = {}
        all
      end
      entries.each { |entry| discard(entry.http) }
    end

    # The connections carry proxy credentials and the destinations too.
    def inspect
      "#<#{self.class.name}>"
    end

    private

    # Runs the block under the lock and then, outside it, closes what has been
    # idle for too long, whatever its destination.
    def synchronize
      expired = []
      result = @mutex.synchronize do
        forget_parent_connections
        expired = take_expired
        yield
      end
      expired.each { |entry| discard(entry.http) }
      result
    end

    def forget_parent_connections
      return if @pid == Process.pid

      @idle = {}
      @pid = Process.pid
    end

    def take_expired
      time = now
      expired = []
      @idle.each_value do |entries|
        gone, kept = entries.partition { |entry| entry.expires_at <= time }
        expired.concat(gone)
        entries.replace(kept)
      end
      @idle.delete_if { |_, entries| entries.empty? }
      expired
    end

    # A socket Net::HTTP closed (`Connection: close`) is not reusable, and
    # neither is one with bytes left over after the response, which would be
    # read as the start of the next one.
    def reusable?(http)
      !NetHttpInternals.io(http).nil? && !NetHttpInternals.leftover?(http)
    end

    # Whether an idle connection is still open with nothing to read. A readable
    # TLS socket is not necessarily closed: it may hold handshake records, such
    # as session tickets. `read_nonblock` consumes those and answers
    # :wait_readable.
    def quiet?(http)
      io = NetHttpInternals.io(http)
      return false unless io
      return true unless io.to_io.wait_readable(0)

      io.read_nonblock(1, exception: false) == :wait_readable
    rescue IOError, SystemCallError, OpenSSL::SSL::SSLError
      false
    end

    def now
      Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end

    @instance = new
  end
end
