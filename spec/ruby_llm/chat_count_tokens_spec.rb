# frozen_string_literal: true

require 'spec_helper'

RSpec.describe RubyLLM::Chat, '#count_tokens' do
  include_context 'with configured RubyLLM'

  it 'asks the provider to count what the chat would send now' do
    chat = RubyLLM.chat(model: 'claude-sonnet-5', provider: :anthropic, assume_model_exists: true)
                  .with_headers('X-Test' => '1')
                  .tap { |c| c.add_message(role: :user, content: 'Hi') }
    provider = chat.instance_variable_get(:@provider)
    allow(provider).to receive(:count_tokens).and_return(9)

    expect(chat.count_tokens).to eq(9)
    expect(provider).to have_received(:count_tokens).with(
      chat.messages, tools: chat.tools, tool_prefs: chat.tool_prefs, model: chat.model,
                     schema: chat.schema, thinking: nil, headers: { 'X-Test' => '1' }
    )
  end

  %i[mistral deepseek xai openrouter ollama].each do |slug|
    it "raises for #{slug}, which has no counting endpoint" do
      chat = RubyLLM.chat(model: 'some-model', provider: slug, assume_model_exists: true)
                    .tap { |c| c.add_message(role: :user, content: 'Hi') }
      expect { chat.count_tokens }.to raise_error(RubyLLM::UnsupportedTokenCountError, /not supported/)
    end
  end
end
