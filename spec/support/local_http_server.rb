# frozen_string_literal: true

require 'json'
require 'openssl'
require 'socket'

# A real HTTP/1.1 server on the loopback, plain or TLS, that counts the
# connections it accepts and lets each example decide how to answer.
class LocalHttpServer
  Request = Struct.new(:connection, :line, :headers, :body)

  # One accepted connection, as the handler sees it.
  class Client
    attr_reader :number

    def initialize(number, socket, raw)
      @number = number
      @socket = socket
      @raw = raw
    end

    def write(data)
      @socket.write(data)
      @socket.flush
    end

    def gets(...) = @socket.gets(...)
    def read(...) = @socket.read(...)

    def respond(body = '{"ok":true}', status: '200 OK', headers: {})
      head = { 'Content-Type' => 'application/json', 'Content-Length' => body.bytesize }.merge(headers)
      write("HTTP/1.1 #{status}\r\n#{head.map { |k, v| "#{k}: #{v}\r\n" }.join}\r\n#{body}")
    end

    # Closes the TCP connection, without a TLS close_notify.
    def drop
      @raw.close
      :closed
    end

    def reset
      @raw.setsockopt(Socket::SOL_SOCKET, Socket::SO_LINGER, [1, 0].pack('ii'))
      drop
    end
  end

  def self.certificate
    @certificate ||= begin
      key = OpenSSL::PKey::RSA.new(2048)
      cert = OpenSSL::X509::Certificate.new
      cert.version = 2
      cert.serial = 1
      cert.subject = cert.issuer = OpenSSL::X509::Name.parse('/CN=127.0.0.1')
      cert.public_key = key.public_key
      cert.not_before = Time.now - 60
      cert.not_after = Time.now + 3600
      extensions = OpenSSL::X509::ExtensionFactory.new(cert, cert)
      cert.add_extension(extensions.create_extension('basicConstraints', 'CA:TRUE', true))
      cert.add_extension(extensions.create_extension('subjectAltName', 'IP:127.0.0.1'))
      cert.sign(key, 'SHA256')
      [cert, key]
    end
  end

  attr_reader :requests

  def initialize(tls: false)
    @tls = tls
    @server = TCPServer.new('127.0.0.1', 0)
    @lock = Mutex.new
    @accepted = 0
    @requests = []
    @sockets = []
    @threads = []
    @handler = ->(client, _request) { client.respond }
    @acceptor = Thread.new { accept_loop }
  end

  def url
    "#{@tls ? 'https' : 'http'}://127.0.0.1:#{@server.addr[1]}"
  end

  # The block answers each request. Returning :closed ends the connection.
  def handle(&handler)
    @handler = handler
  end

  def connections
    @lock.synchronize { @accepted }
  end

  def stop
    @acceptor.kill.join
    @server.close
    @threads.each { |thread| thread.kill.join }
    @sockets.each { |socket| socket.close unless socket.closed? }
  end

  private

  def accept_loop
    loop do
      raw = @server.accept
      number = @lock.synchronize { @accepted += 1 }
      @sockets << raw
      @threads << Thread.new { serve(raw, number) }
    end
  end

  def serve(raw, number)
    client = Client.new(number, @tls ? accept_tls(raw) : raw, raw)
    while (request = read_request(client))
      @lock.synchronize { @requests << request }
      break if @handler.call(client, request) == :closed
    end
    raw.close unless raw.closed?
  rescue IOError, SystemCallError, OpenSSL::SSL::SSLError
    # The client went away, which several examples do on purpose.
    raw.close unless raw.closed?
  end

  def accept_tls(raw)
    context = OpenSSL::SSL::SSLContext.new
    context.cert, context.key = self.class.certificate
    socket = OpenSSL::SSL::SSLSocket.new(raw, context)
    socket.accept
    socket
  end

  def read_request(client)
    line = client.gets("\r\n")
    return unless line

    headers = {}
    while (header = client.gets("\r\n")) && header != "\r\n"
      name, value = header.split(':', 2)
      headers[name.downcase] = value.strip
    end
    length = headers['content-length'].to_i
    Request.new(client.number, line.strip, headers, length.positive? ? client.read(length) : '')
  end
end
