# frozen_string_literal: true

require 'spec_helper'

RSpec.describe RubyLLM::Providers::OpenAI::CountTokens do # rubocop:disable RSpec/MultipleMemoizedHelpers
  include_context 'with configured RubyLLM'

  let(:url) { 'https://api.openai.com/v1/responses/input_tokens' }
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
    RubyLLM.chat(model: 'gpt-5.5', provider: :openai, assume_model_exists: true)
           .with_instructions('You are Ana.')
           .with_tools(tool_class)
           .with_schema(schema)
           .tap { |c| c.add_message(role: :user, content: 'Hi') }
  end
  let(:provider) { chat.instance_variable_get(:@provider) }
  let(:completion) do
    provider.send(:render_payload, chat.messages, tools: chat.tools, temperature: nil, model: chat.model,
                                                  schema: chat.schema)
  end

  def stub_count(status: 200, body: { object: 'response.input_tokens', input_tokens: 55 })
    stub_request(:post, url).to_return(status:, body: body.to_json, headers: { 'Content-Type' => 'application/json' })
  end

  def sent_body(stub)
    body = nil
    expect(stub.with { |req| body = JSON.parse(req.body) }).to have_been_requested
    body
  end

  it 'writes the completion payload in the Responses shape' do
    stub = stub_count
    expect(chat.count_tokens).to eq(55)
    body = sent_body(stub)

    function = completion[:tools].first[:function]
    expect(body['model']).to eq('gpt-5.5')
    expect(body['instructions']).to eq('You are Ana.')
    expect(body['input']).to eq([{ 'role' => 'user', 'content' => 'Hi' }])
    expect(body['tools']).to eq([{ 'type' => 'function', 'name' => function[:name],
                                   'description' => function[:description],
                                   'parameters' => JSON.parse(function[:parameters].to_json), 'strict' => false }])
    expect(body['text']).to eq('format' => JSON.parse(
      { type: 'json_schema' }.merge(completion[:response_format][:json_schema]).to_json
    ))
    expect(body).not_to include('messages', 'response_format', 'stream', 'temperature')
  end

  it 'keeps a strict tool strict' do
    tool_class.strict
    stub = stub_count
    chat.count_tokens
    expect(sent_body(stub)['tools'].first['strict']).to be(true)
  end

  it 'carries tool calls and their results as items' do
    call = RubyLLM::ToolCall.new(id: 'call_1', name: 'lookup_case', arguments: { document: '1' })
    chat.add_message(role: :assistant, content: '', tool_calls: { 'call_1' => call })
    chat.add_message(role: :tool, content: 'found', tool_call_id: 'call_1')
    stub = stub_count

    chat.count_tokens

    expect(sent_body(stub)['input'].drop(1)).to eq(
      [{ 'type' => 'function_call', 'call_id' => 'call_1', 'name' => 'lookup_case', 'arguments' => '{"document":"1"}' },
       { 'type' => 'function_call_output', 'call_id' => 'call_1', 'output' => 'found' }]
    )
  end

  it 'names a forced tool the Responses way' do
    chat.with_tool(tool_class, choice: :lookup_case)
    stub = stub_count
    chat.count_tokens
    expect(sent_body(stub)['tool_choice']).to eq('type' => 'function', 'name' => 'lookup_case')
  end

  it 'refuses a request with no message to count' do
    empty = RubyLLM.chat(model: 'gpt-5.5', provider: :openai, assume_model_exists: true).with_instructions('x')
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
      stub_count(status:, body: { error: { message: 'nope', code: 'rate_limit_exceeded' } })
      expect { chat.count_tokens }.to(raise_error { |e| expect(e.class.name).to eq(error.name) })
    end
  end

  it 'maps insufficient_quota to PaymentRequiredError' do
    stub_count(status: 429, body: { error: { message: 'quota', code: 'insufficient_quota' } })
    expect { chat.count_tokens }.to(raise_error { |e| expect(e.class.name).to eq('RubyLLM::PaymentRequiredError') })
  end
end
