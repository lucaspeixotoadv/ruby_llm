# frozen_string_literal: true

module RubyLLM
  module Providers
    # Anthropic Claude API integration.
    class Anthropic < Provider
      include Anthropic::Chat
      include Anthropic::CountTokens
      include Anthropic::Embeddings
      include Anthropic::Media
      include Anthropic::Models
      include Anthropic::Streaming
      include Anthropic::Tools

      # Anthropic answers 400 invalid_request_error when the credit balance
      # runs out.
      BILLING_EXHAUSTED_PATTERNS = [/credit balance is too low/i].freeze

      def api_base
        @config.anthropic_api_base || 'https://api.anthropic.com'
      end

      # Tool results take image and document blocks.
      def tool_results_carry_attachments?
        true
      end

      def billing_exhausted?(response)
        error_message_matches?(response, BILLING_EXHAUSTED_PATTERNS)
      end

      def maybe_normalize_temperature(temperature, model)
        Temperature.normalize(temperature, model)
      end

      def headers
        {
          'x-api-key' => @config.anthropic_api_key,
          'anthropic-version' => '2023-06-01'
        }
      end

      class << self
        def capabilities
          Anthropic::Capabilities
        end

        def configuration_options
          %i[anthropic_api_key anthropic_api_base]
        end

        def configuration_requirements
          %i[anthropic_api_key]
        end
      end
    end
  end
end
