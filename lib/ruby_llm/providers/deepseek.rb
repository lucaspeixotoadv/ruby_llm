# frozen_string_literal: true

module RubyLLM
  module Providers
    # DeepSeek API integration.
    class DeepSeek < OpenAI
      include DeepSeek::Chat

      # Inherits the request shape of its parent, not an endpoint that counts it.
      def counts_tokens?
        false
      end

      def api_base
        @config.deepseek_api_base || 'https://api.deepseek.com'
      end

      def headers
        {
          'Authorization' => "Bearer #{@config.deepseek_api_key}"
        }
      end

      class << self
        def capabilities
          DeepSeek::Capabilities
        end

        def configuration_options
          %i[deepseek_api_key deepseek_api_base]
        end

        def configuration_requirements
          %i[deepseek_api_key]
        end
      end
    end
  end
end
