# frozen_string_literal: true

require 'spec_helper'

RSpec.describe RubyLLM::Providers::Anthropic::CountTokens do
  include_context 'with configured RubyLLM'

  let(:url) { 'https://api.anthropic.com/v1/messages/count_tokens' }
  let(:tool_class) do
    Class.new(RubyLLM::Tool) do
      def self.name = 'LookupCase'
      description 'Looks up a case'
      param :document, desc: 'CPF of the holder'

      def execute(document:) = document
    end
  end
  let(:schema) { { type: 'object', properties: { answer: { type: 'string' } }, required: ['answer'] } }
  let(:chat) do
    RubyLLM.chat(model: 'claude-sonnet-5', provider: :anthropic, assume_model_exists: true)
           .with_instructions('You are Ana.')
           .with_tools(tool_class)
           .with_schema(schema)
           .tap { |c| c.add_message(role: :user, content: 'Hi') }
  end
  let(:provider) { chat.instance_variable_get(:@provider) }

  def stub_count(status: 200, body: { input_tokens: 321 })
    stub_request(:post, url).to_return(status:, body: body.to_json, headers: { 'Content-Type' => 'application/json' })
  end

  it 'sends the payload the completion sends, without the generation fields' do
    stub = stub_count
    completion = provider.send(:render_payload, chat.messages, tools: chat.tools, temperature: nil,
                                                               model: chat.model, schema: chat.schema)

    expect(chat.count_tokens).to eq(321)

    expected = JSON.parse(completion.except(:max_tokens, :stream).to_json)
    expect(stub.with { |req| JSON.parse(req.body) == expected }).to have_been_requested
    expect(expected.keys).to include('system', 'tools', 'messages', 'output_config')
    expect(expected).not_to include('max_tokens', 'stream', 'temperature')
  end

  it 'authenticates like the completion' do
    stub = stub_count.with(headers: { 'x-api-key' => 'test', 'anthropic-version' => '2023-06-01' })
    chat.count_tokens
    expect(stub).to have_been_requested
  end

  it 'refuses a request with no message to count' do
    empty = RubyLLM.chat(model: 'claude-sonnet-5', provider: :anthropic, assume_model_exists: true)
                   .with_instructions('You are Ana.')
    expect { empty.count_tokens }.to raise_error(ArgumentError, /no message/)
  end

  it 'fails when the answer has no count' do
    stub_count(body: {})
    expect { chat.count_tokens }.to raise_error(RubyLLM::Error, /input_tokens/)
  end

  {
    401 => RubyLLM::UnauthorizedError,
    429 => RubyLLM::RateLimitError,
    402 => RubyLLM::PaymentRequiredError
  }.each do |status, error|
    it "maps #{status} to #{error}" do
      stub_count(status:, body: { error: { message: 'nope' } })
      expect { chat.count_tokens }.to(raise_error { |e| expect(e.class.name).to eq(error.name) })
    end
  end

  it 'maps an exhausted credit balance to PaymentRequiredError' do
    stub_count(status: 400, body: { error: { message: 'Your credit balance is too low to access the API' } })
    expect { chat.count_tokens }.to(raise_error { |e| expect(e.class.name).to eq('RubyLLM::PaymentRequiredError') })
  end
end
