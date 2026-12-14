# frozen_string_literal: true

require 'spec_helper'

RSpec.describe RubyLLM::Providers::Gemini::CountTokens do
  include_context 'with configured RubyLLM'

  let(:url) { 'https://generativelanguage.googleapis.com/v1beta/models/gemini-3.8-flash:countTokens' }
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
    RubyLLM.chat(model: 'gemini-3.8-flash', provider: :gemini, assume_model_exists: true)
           .with_instructions('You are Ana.')
           .with_tools(tool_class)
           .with_schema(schema)
           .tap { |c| c.add_message(role: :user, content: 'Hi') }
  end
  let(:provider) { chat.instance_variable_get(:@provider) }

  def stub_count(status: 200, body: { totalTokens: 77 })
    stub_request(:post, url).to_return(status:, body: body.to_json, headers: { 'Content-Type' => 'application/json' })
  end

  it 'sends the generateContent body of the completion inside generateContentRequest' do
    stub = stub_count
    completion = provider.send(:render_payload, chat.messages, tools: chat.tools, temperature: nil,
                                                               model: chat.model, schema: chat.schema)

    expect(chat.count_tokens).to eq(77)

    expected = JSON.parse({ generateContentRequest: completion.merge(model: 'models/gemini-3.8-flash') }.to_json)
    expect(stub.with { |req| JSON.parse(req.body) == expected }).to have_been_requested
    request = expected['generateContentRequest']
    expect(request.keys).to include('systemInstruction', 'tools', 'contents', 'generationConfig')
    expect(expected).not_to have_key('contents')
  end

  it 'refuses a request with no message to count' do
    empty = RubyLLM.chat(model: 'gemini-3.8-flash', provider: :gemini, assume_model_exists: true)
                   .with_instructions('You are Ana.')
    expect { empty.count_tokens }.to raise_error(ArgumentError, /no message/)
  end

  it 'fails when the answer has no count' do
    stub_count(body: {})
    expect { chat.count_tokens }.to raise_error(RubyLLM::Error, /totalTokens/)
  end

  {
    401 => RubyLLM::UnauthorizedError,
    429 => RubyLLM::RateLimitError
  }.each do |status, error|
    it "maps #{status} to #{error}" do
      stub_count(status:, body: { error: { message: 'nope' } })
      expect { chat.count_tokens }.to(raise_error { |e| expect(e.class.name).to eq(error.name) })
    end
  end

  it 'maps a spending cap to PaymentRequiredError' do
    stub_count(status: 429, body: { error: { message: 'Your project has exceeded its monthly spending cap' } })
    expect { chat.count_tokens }.to(raise_error { |e| expect(e.class.name).to eq('RubyLLM::PaymentRequiredError') })
  end
end
