# frozen_string_literal: true

require 'spec_helper'

# Requests stubbed with WebMock, which stands in for Net::HTTP, as in the suite
# of an application that uses the library. The pooled adapter's own examples
# need real sockets and turn it off.
RSpec.describe RubyLLM::HttpConnectionPool do
  let(:url) { 'https://provider.invalid/v1/echo' }
  let(:pool) { described_class.instance }

  after { RubyLLM.close_idle_connections }

  def outcomes(idle)
    config = RubyLLM::Configuration.new
    config.openai_api_key = 'key'
    config.openai_api_base = 'https://provider.invalid/v1'
    config.max_retries = 0
    config.keep_alive_idle_seconds = idle
    connection = RubyLLM::Provider.providers.fetch(:openai).new(config).connection
    Array.new(2) { yield connection }
  end

  def plain(connection)
    connection.post('echo', { n: 1 }).body
  rescue RubyLLM::Error, Faraday::Error => e
    [e.class, e.message]
  end

  def stream(connection)
    received = +''
    connection.post('echo', { n: 1 }) { |request| request.options.on_data = proc { |chunk, _| received << chunk } }
    received
  end

  {
    'a response' => ->(stub) { stub.to_return(body: '{"ok":true}', headers: { 'Content-Type' => 'application/json' }) },
    'an error status' => ->(stub) { stub.to_return(status: 500, body: '{"error":{"message":"no"}}') },
    'a timeout' => lambda(&:to_timeout),
    'a closed connection' => ->(stub) { stub.to_raise(Errno::ECONNRESET) }
  }.each do |name, answer|
    it "behaves as without the option for #{name}, and keeps nothing" do
      answer.call(stub_request(:post, url))

      expect(outcomes(60) { |c| plain(c) }).to eq(outcomes(nil) { |c| plain(c) })
      expect(pool.instance_variable_get(:@idle).values.flatten).to be_empty
    end
  end

  it 'streams as without the option, and keeps nothing' do
    stub_request(:post, url).to_return(body: "data: {}\n\n")

    expect(outcomes(60) { |c| stream(c) }).to eq(outcomes(nil) { |c| stream(c) })
    expect(pool.instance_variable_get(:@idle).values.flatten).to be_empty
  end
end
