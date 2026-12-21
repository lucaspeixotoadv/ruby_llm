# frozen_string_literal: true

require 'spec_helper'
require 'tempfile'
require 'timeout'
require_relative '../support/local_http_server'

RSpec.describe RubyLLM::PooledNetHttpAdapter do
  let(:tls) { false }
  let(:server) { LocalHttpServer.new(tls: tls) }
  let(:config) { build_config }

  around do |example|
    # WebMock replaces Net::HTTP, and these examples are about real sockets.
    WebMock.disable!
    certificate = Tempfile.new(['server', '.pem'])
    certificate.write(LocalHttpServer.certificate.first.to_pem)
    certificate.flush
    previous = ENV.fetch('SSL_CERT_FILE', nil)
    ENV['SSL_CERT_FILE'] = certificate.path
    begin
      # A hang is a failure, not a stuck suite.
      Timeout.timeout(20) { example.run }
    ensure
      ENV['SSL_CERT_FILE'] = previous
      certificate.close!
      WebMock.enable!
    end
  end

  after do
    RubyLLM.close_idle_connections
    server.stop
  end

  def build_config(idle: 60, timeout: 10, url: server.url, **options)
    RubyLLM::Configuration.new.tap do |config|
      config.openai_api_key = 'key-a'
      config.openai_api_base = "#{url}/v1"
      config.max_retries = 0
      config.request_timeout = timeout
      config.keep_alive_idle_seconds = idle
      options.each { |name, value| config.public_send("#{name}=", value) }
    end
  end

  def connection(config = self.config, provider: :openai)
    RubyLLM::Provider.providers.fetch(provider).new(config).connection
  end

  def post(connection = self.connection, payload = { n: 1 })
    connection.post('echo', payload)
  end

  def chat_body
    JSON.generate(
      model: 'm', choices: [{ index: 0, message: { role: 'assistant', content: 'hi' }, finish_reason: 'stop' }],
      usage: { prompt_tokens: 1, completion_tokens: 1, total_tokens: 2 }
    )
  end

  def sse_chunk(client, content)
    event = "data: #{JSON.generate(model: 'm', choices: [{ index: 0, delta: { content: content } }])}\n\n"
    client.write("#{event.bytesize.to_s(16)}\r\n#{event}\r\n")
  end

  def sse_head(client)
    client.write("HTTP/1.1 200 OK\r\nContent-Type: text/event-stream\r\nTransfer-Encoding: chunked\r\n\r\n")
  end

  # Holds every request until `count` of them have arrived.
  def answer_after(count)
    arrived = Queue.new
    gate = Queue.new
    server.handle do |client, _request|
      arrived << true
      gate.pop
      client.respond
    end
    yield
    count.times { arrived.pop }
    count.times { gate << true }
  end

  [false, true].each do |secure|
    context "with #{secure ? 'TLS' : 'plain HTTP'}" do
      let(:tls) { secure }

      it 'sends the next request on the same connection' do
        expect([post.body, post.body]).to eq([{ 'ok' => true }] * 2)
        expect(server.connections).to eq(1)
      end

      it 'opens a connection per request without keep_alive_idle_seconds' do
        plain = build_config(idle: nil)
        2.times { post(connection(plain)) }

        expect(server.connections).to eq(2)
      end

      it 'replaces a connection the server closed while it was idle' do
        closed = Queue.new
        server.handle do |client, _request|
          client.respond
          next unless client.number == 1

          client.drop
          closed << true
          :closed
        end
        post
        closed.pop

        expect(post.status).to eq(200)
        expect(server.connections).to eq(2)
        expect(server.requests.map(&:connection)).to eq([1, 2])
      end

      %i[drop reset].each do |way|
        it "repeats once on a new connection when the server answers a reused one with #{way}" do
          server.handle do |client, _request|
            next client.public_send(way) if client.number == 1 && server.requests.size == 2

            client.respond
          end
          post

          expect(post.body).to eq('ok' => true)
          expect(server.requests.map(&:connection)).to eq([1, 1, 2])
          expect(server.requests[1].body).to eq(server.requests[2].body)
        end
      end

      it 'does not repeat a second time' do
        server.handle do |client, _request|
          next client.drop if server.requests.size > 1

          client.respond
        end
        post

        expect { post }.to raise_error(Faraday::Error)
        expect(server.requests.map(&:connection)).to eq([1, 1, 2])
      end

      it 'does not repeat on a new connection' do
        server.handle { |client, _request| client.drop }

        expect { post }.to raise_error(Faraday::Error)
        expect(server.requests.size).to eq(1)
      end

      it 'does not repeat once a byte of the response has arrived' do
        server.handle do |client, _request|
          next client.respond if server.requests.size == 1

          client.write('HTTP/1.1 2')
          client.drop
        end
        post

        expect { post }.to raise_error(Faraday::Error)
        expect(server.requests.size).to eq(2)
      end

      it 'keeps the parent process connection usable after a fork' do
        post
        child = fork do
          ok = post.status == 200
          RubyLLM.close_idle_connections
          exit!(ok ? 0 : 1)
        end
        _, status = Process.wait2(child)

        expect(status).to be_success
        expect(post.status).to eq(200)
        expect(server.connections).to eq(2)
        expect(server.requests.map(&:connection)).to eq([1, 2, 1])
      end
    end
  end

  it 'repeats an upload with the whole body' do
    server.handle do |client, _request|
      next client.drop if server.requests.size == 2

      client.respond
    end
    file = Tempfile.new('upload')
    file.write('contents of the file')
    file.flush
    upload = -> { connection.post('echo', { file: Faraday::Multipart::FilePart.new(file.path, 'text/plain') }) }
    post

    expect(upload.call.status).to eq(200)
    expect(server.requests.map(&:connection)).to eq([1, 1, 2])
    expect(server.requests[2].body).to include('contents of the file')
    expect(server.requests[2].body.bytesize).to eq(server.requests[1].body.bytesize)
  ensure
    file&.close!
  end

  it 'shares a connection between contexts, keys and providers of the same host' do
    server.handle { |client, _request| client.respond(chat_body) }
    chat = lambda do |provider, key|
      context = RubyLLM.context do |c|
        c.public_send("#{provider}_api_key=", key)
        c.public_send("#{provider}_api_base=", "#{server.url}/v1")
        c.keep_alive_idle_seconds = 60
      end
      context.chat(model: 'm', provider: provider, assume_model_exists: true).ask('hi')
    end

    chat.call(:openai, 'key-a')
    chat.call(:openai, 'key-b')
    chat.call(:deepseek, 'key-c')

    expect(server.connections).to eq(1)
    expect(server.requests.map { |r| r.headers['authorization'] })
      .to eq(['Bearer key-a', 'Bearer key-b', 'Bearer key-c'])
  end

  context 'with TLS options' do
    let(:tls) { true }

    def post_with_ssl(options)
      conn = connection
      options.each { |name, value| conn.connection.ssl[name] = value }
      post(conn)
    end

    it 'shares a connection however the default is spelled' do
      post_with_ssl({})
      post_with_ssl(verify: true)

      expect(server.connections).to eq(1)
    end

    it 'does not share a connection between different setups' do
      post_with_ssl({})
      post_with_ssl(verify: false)

      expect(server.connections).to eq(2)
    end
  end

  it 'does not share a connection between proxy credentials' do
    %w[one two one].each do |user|
      proxy = server.url.sub('//', "//#{user}:secret@")
      post(connection(build_config(url: 'http://provider.invalid', http_proxy: proxy)))
    end

    expect(server.connections).to eq(2)
    expect(server.requests.map(&:connection)).to eq([1, 2, 1])
    expect(RubyLLM::HttpConnectionPool.instance.inspect).not_to include('secret')
  end

  it 'closes connections idle past the limit, to any destination' do
    other = LocalHttpServer.new
    closed = Queue.new
    server.handle do |client, _request|
      client.respond
      client.gets
      closed << client.number
      :closed
    end
    post
    pool = RubyLLM::HttpConnectionPool.instance
    later = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 61
    allow(pool).to receive(:now).and_return(later)

    post(connection(build_config(url: other.url)))

    expect(closed.pop).to eq(1)
    post
    expect(server.connections).to eq(2)
  ensure
    other&.stop
  end

  it 'reuses a connection idle for longer than the two seconds Net::HTTP allows by itself' do
    post
    later = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 30
    allow(Process).to receive(:clock_gettime).and_call_original
    allow(Process).to receive(:clock_gettime).with(Process::CLOCK_MONOTONIC).and_return(later)

    post

    expect(server.connections).to eq(1)
  end

  context 'with TLS records pending on an idle connection' do
    let(:tls) { true }
    let(:pool) { RubyLLM::HttpConnectionPool.instance }

    # Session tickets arrive after the handshake and stay unread until the
    # first response, so a connection that sent nothing has them pending.
    let!(:http) do
      uri = URI(server.url)
      Net::HTTP.new(uri.host, uri.port).tap do |http|
        http.use_ssl = true
        http.ca_file = ENV.fetch('SSL_CERT_FILE')
        http.start
        RubyLLM::NetHttpInternals.io(http).to_io.wait_readable(5) || raise('The server sent no session ticket')
      end
    end

    after { http.finish if http.started? }

    it 'consumes them and reuses the connection' do
      pool.checkin(:destination, http, 60)

      expect(pool.checkout(:destination)).to equal(http)
      expect(RubyLLM::NetHttpInternals.io(http).to_io.wait_readable(0)).to be_falsey
      expect(http.get('/').code).to eq('200')
    end

    # A record may arrive after the pool looked at the socket. Net::HTTP's own
    # check would then block on it, in the versions that use `eof?`.
    it 'sends the request with one that arrived after the pool looked' do
      # As after an earlier response, which is when Net::HTTP checks.
      http.instance_variable_set(:@last_communicated, Process.clock_gettime(Process::CLOCK_MONOTONIC))
      allow(pool).to receive(:quiet?).and_return(true)
      pool.checkin(:destination, http, 60)
      socket = RubyLLM::NetHttpInternals.io(http).to_io
      allow(socket).to receive(:wait_readable).and_call_original

      response = Timeout.timeout(5) { pool.checkout(:destination).get('/') }

      expect(response.code).to eq('200')
      expect(socket).not_to have_received(:wait_readable).with(0)
    end
  end

  it 'closes the connection when the server asks for it' do
    server.handle do |client, _request|
      client.respond(headers: { 'Connection' => 'close' })
    end
    2.times { post }

    expect(server.connections).to eq(2)
  end

  it 'keeps the connection after an error status read to the end' do
    server.handle do |client, _request|
      client.respond('{"error":{"message":"no"}}', status: '400 Bad Request')
    end
    2.times { expect { post }.to raise_error(RubyLLM::BadRequestError) }

    expect(server.connections).to eq(1)
  end

  it 'does not repeat a request that timed out, and closes its connection' do
    server.handle do |client, _request|
      client.respond if server.requests.size != 2
    end
    post
    impatient = connection(build_config(timeout: 0.2))

    expect { post(impatient) }.to raise_error(Faraday::TimeoutError)
    expect(server.requests.map(&:connection)).to eq([1, 1])

    post
    expect(server.requests.map(&:connection)).to eq([1, 1, 2])
  end

  it 'writes the timeouts of each request on the connection it reuses' do
    pool = RubyLLM::HttpConnectionPool.instance
    idle_timeouts = lambda do
      http = pool.instance_variable_get(:@idle).values.flatten.first.http
      [http.open_timeout, http.read_timeout, http.write_timeout]
    end

    post(connection(build_config(timeout: 7)))
    expect(idle_timeouts.call).to eq([7, 7, 7])

    post(connection(build_config(timeout: nil)))
    expect(idle_timeouts.call).to eq([60, 60, 60])
    expect(server.connections).to eq(1)
  end

  it 'keeps each concurrent request on its own timeout' do
    arrived = Queue.new
    gate = Queue.new
    server.handle do |client, request|
      arrived << true
      next unless request.body.include?('"patient"')

      gate.pop
      client.respond
    end
    patient = Thread.new { post(connection(build_config(timeout: 10)), { who: 'patient' }).status }
    impatient = Thread.new do
      post(connection(build_config(timeout: 0.2)), { who: 'impatient' })
    rescue Faraday::TimeoutError => e
      e
    end
    2.times { arrived.pop }

    expect(impatient.value).to be_a(Faraday::TimeoutError)
    gate << true
    expect(patient.value).to eq(200)
  end

  it 'opens as many connections as there are simultaneous requests, and waits for none' do
    threads = []
    2.times do
      answer_after(3) { threads = Array.new(3) { Thread.new { post.status } } }
      expect(threads.map(&:value)).to eq([200] * 3)
    end
    expect(server.connections).to eq(3)

    answer_after(5) { threads = Array.new(5) { Thread.new { post.status } } }
    expect(threads.map(&:value)).to eq([200] * 5)
    expect(server.connections).to eq(5)
  end

  describe 'a stream abandoned midway' do
    let(:release) { Queue.new }
    let(:chat) do
      context = RubyLLM::Context.new(config)
      context.chat(model: 'm', provider: :openai, assume_model_exists: true)
    end

    before do
      server.handle do |client, _request|
        next client.respond unless client.number == 1 && server.requests.size == 1

        sse_head(client)
        sse_chunk(client, 'first')
        release.pop
        sse_chunk(client, 'second')
        client.write("0\r\n\r\n")
      end
    end

    # The server is still holding the rest of the stream, so a request sent on
    # that connection would never be answered.
    def expect_next_request_on_a_new_connection
      expect(post.body).to eq('ok' => true)
      expect(server.connections).to eq(2)
    end

    it 'closes the connection when the block raises' do
      expect { chat.ask('hi') { raise ArgumentError, 'stop' } }.to raise_error(ArgumentError, 'stop')
      expect_next_request_on_a_new_connection
    end

    it 'closes the connection when the block throws' do
      catch(:enough) { chat.ask('hi') { throw :enough } }
      expect_next_request_on_a_new_connection
    end

    it 'closes the connection when the thread is interrupted' do
      reading = Queue.new
      thread = Thread.new do
        Thread.current.report_on_exception = false
        chat.ask('hi') { reading << true }
      end
      reading.pop
      thread.raise(Interrupt, 'cancelled')

      expect { thread.value }.to raise_error(Interrupt)
      expect_next_request_on_a_new_connection
    end

    it 'keeps the connection of a stream read to the end' do
      release << true
      chat.ask('hi') { |_chunk| nil }
      post

      expect(server.connections).to eq(1)
    end
  end

  it 'closes the idle connections on demand' do
    post
    RubyLLM.close_idle_connections
    post

    expect(server.connections).to eq(2)
  end

  describe 'configuration' do
    it 'refuses another Faraday adapter' do
      conflicting = build_config(faraday_adapter: :test)

      expect { connection(conflicting) }.to raise_error(RubyLLM::ConfigurationError, /faraday_adapter is :test/)
    end

    [0, -1, '30', Float::INFINITY, true].each do |value|
      it "refuses #{value.inspect} seconds" do
        expect { RubyLLM::Configuration.new.keep_alive_idle_seconds = value }
          .to raise_error(RubyLLM::ConfigurationError)
      end
    end

    it 'reads a blank value as absent' do
      config.keep_alive_idle_seconds = ''

      expect(config.keep_alive_idle_seconds).to be_nil
    end
  end
end
