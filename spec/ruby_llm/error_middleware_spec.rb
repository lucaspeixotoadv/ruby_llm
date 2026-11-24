# frozen_string_literal: true

require 'spec_helper'

RSpec.describe RubyLLM::ErrorMiddleware do
  describe '.parse_error' do
    let(:provider) { instance_double(RubyLLM::Provider, parse_error: 'provider error', billing_exhausted?: false) }

    it 'maps 502 to ServiceUnavailableError' do
      response = Struct.new(:status, :body).new(502, '{"error":{"message":"down"}}')

      expect do
        described_class.parse_error(provider: provider, response: response)
      end.to raise_error(RubyLLM::ServiceUnavailableError)
    end

    it 'maps 503 to ServiceUnavailableError' do
      response = Struct.new(:status, :body).new(503, '{"error":{"message":"down"}}')

      expect do
        described_class.parse_error(provider: provider, response: response)
      end.to raise_error(RubyLLM::ServiceUnavailableError)
    end

    it 'maps 504 to ServiceUnavailableError' do
      response = Struct.new(:status, :body).new(504, '{"error":{"message":"timeout"}}')

      expect do
        described_class.parse_error(provider: provider, response: response)
      end.to raise_error(RubyLLM::ServiceUnavailableError)
    end

    it 'maps context-length-like 429 errors to ContextLengthExceededError' do
      response = Struct.new(:status, :body).new(429, '{"error":{"message":"Request too large for model"}}')
      provider = instance_double(RubyLLM::Provider, parse_error: 'Request too large for model',
                                                    billing_exhausted?: false)

      expect do
        described_class.parse_error(provider: provider, response: response)
      end.to raise_error(RubyLLM::ContextLengthExceededError)
    end

    it 'keeps regular 429 errors as RateLimitError' do
      response = Struct.new(:status, :body).new(429, '{"error":{"message":"Rate limit exceeded"}}')
      provider = instance_double(RubyLLM::Provider, parse_error: 'Rate limit exceeded', billing_exhausted?: false)

      expect do
        described_class.parse_error(provider: provider, response: response)
      end.to raise_error(RubyLLM::RateLimitError)
    end

    it 'maps context-length-like 400 errors to ContextLengthExceededError' do
      msg = "This model's maximum context length is 8192 tokens."
      response = Struct.new(:status, :body).new(400, %({"error":{"message":"#{msg}"}}))
      provider = instance_double(RubyLLM::Provider, parse_error: msg, billing_exhausted?: false)

      expect do
        described_class.parse_error(provider: provider, response: response)
      end.to raise_error(RubyLLM::ContextLengthExceededError)
    end

    it "maps Anthropic's 'prompt is too long' 400 error to ContextLengthExceededError" do
      msg = 'prompt is too long: 209025 tokens > 200000 maximum'
      response = Struct.new(:status, :body).new(400, %({"error":{"message":"#{msg}"}}))
      provider = instance_double(RubyLLM::Provider, parse_error: msg, billing_exhausted?: false)

      expect do
        described_class.parse_error(provider: provider, response: response)
      end.to raise_error(RubyLLM::ContextLengthExceededError)
    end

    it 'keeps regular 400 errors as BadRequestError' do
      response = Struct.new(:status, :body).new(400, '{"error":{"message":"Invalid model specified"}}')
      provider = instance_double(RubyLLM::Provider, parse_error: 'Invalid model specified', billing_exhausted?: false)

      expect do
        described_class.parse_error(provider: provider, response: response)
      end.to raise_error(RubyLLM::BadRequestError)
    end
  end

  describe '.parse_error with the billing signals of each provider' do
    include_context 'with configured RubyLLM'

    def response_for(status, body)
      Struct.new(:status, :body).new(status, body.to_json)
    end

    def error_for(provider_class, status, body)
      provider = provider_class.new(RubyLLM.config)
      described_class.parse_error(provider: provider, response: response_for(status, body))
    rescue RubyLLM::Error => e
      e
    end

    let(:gemini) { RubyLLM::Providers::Gemini }
    let(:openai) { RubyLLM::Providers::OpenAI }
    let(:anthropic) { RubyLLM::Providers::Anthropic }

    def gemini_error(message)
      { error: { code: 429, message: message, status: 'RESOURCE_EXHAUSTED' } }
    end

    it 'maps the Gemini spending cap 429 to PaymentRequiredError' do
      message = 'Your project has exceeded its monthly spending cap. Please go to AI Studio to manage your spend cap.'

      expect(error_for(gemini, 429, gemini_error(message))).to be_a(RubyLLM::PaymentRequiredError)
    end

    it 'maps the Gemini depleted prepayment credits 429 to PaymentRequiredError' do
      message = 'Your prepayment credits are depleted. Please go to AI Studio to manage your project.'

      expect(error_for(gemini, 429, gemini_error(message))).to be_a(RubyLLM::PaymentRequiredError)
    end

    it 'keeps the Gemini per-minute quota 429 as RateLimitError' do
      message = 'You exceeded your current quota, please check your plan and billing details. ' \
                'Quota exceeded for metric: generativelanguage.googleapis.com/generate_content_free_tier_requests, ' \
                'limit: 15 per minute'

      expect(error_for(gemini, 429, gemini_error(message))).to be_a(RubyLLM::RateLimitError)
    end

    it 'maps the OpenAI insufficient_quota 429 to PaymentRequiredError by its code' do
      body = { error: { message: 'Something unrelated to the words', type: 'insufficient_quota',
                        code: 'insufficient_quota' } }

      expect(error_for(openai, 429, body)).to be_a(RubyLLM::PaymentRequiredError)
    end

    it 'keeps the OpenAI rate_limit_exceeded 429 as RateLimitError even when the message talks about quota' do
      body = { error: { message: 'You exceeded your current quota, please check your plan and billing details.',
                        type: 'requests', code: 'rate_limit_exceeded' } }

      expect(error_for(openai, 429, body)).to be_a(RubyLLM::RateLimitError)
    end

    it 'maps the Anthropic low credit balance 400 to PaymentRequiredError' do
      body = { type: 'error', error: { type: 'invalid_request_error',
                                       message: 'Your credit balance is too low to access the Anthropic API.' } }

      expect(error_for(anthropic, 400, body)).to be_a(RubyLLM::PaymentRequiredError)
    end

    it 'keeps a plain 429 as RateLimitError for every provider' do
      [[gemini, gemini_error('Resource has been exhausted (e.g. check quota).')],
       [openai, { error: { message: 'Rate limit reached', code: 'rate_limit_exceeded' } }],
       [anthropic, { type: 'error', error: { type: 'rate_limit_error', message: 'Slow down.' } }]].each do |klass, body|
        expect(error_for(klass, 429, body)).to be_a(RubyLLM::RateLimitError)
      end
    end

    it 'reads the billing signal from a streamed error body that is already parsed' do
      body = { 'error' => { 'code' => 'insufficient_quota', 'message' => 'x' } }
      response = Struct.new(:status, :body).new(500, body)

      expect do
        described_class.parse_error(provider: openai.new(RubyLLM.config), response: response)
      end.to raise_error(RubyLLM::PaymentRequiredError)
    end

    it 'keeps the context length mapping for a 400 and a 429' do
      [400, 429].each do |status|
        error = error_for(openai, status, { error: { message: "This model's maximum context length is 8192 tokens." } })
        expect(error).to be_a(RubyLLM::ContextLengthExceededError)
      end
    end
  end
end
