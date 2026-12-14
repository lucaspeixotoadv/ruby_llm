# frozen_string_literal: true

module RubyLLM
  module Providers
    # OpenAI API integration.
    class OpenAI < Provider
      include OpenAI::Chat
      include OpenAI::CountTokens
      include OpenAI::Embeddings
      include OpenAI::Models
      include OpenAI::Moderation
      include OpenAI::Streaming
      include OpenAI::Tools
      include OpenAI::Images
      include OpenAI::Media
      include OpenAI::Transcription

      # OpenAI answers 429 with the error code `insufficient_quota` when the
      # account is out of credits. A real rate limit carries the code
      # `rate_limit_exceeded`, so the code decides and the message does not.
      INSUFFICIENT_QUOTA_CODE = 'insufficient_quota'

      def api_base
        @config.openai_api_base || 'https://api.openai.com/v1'
      end

      def billing_exhausted?(response)
        body = try_parse_json(response.body)
        error = body['error'] if body.is_a?(Hash)
        error.is_a?(Hash) && error['code'] == INSUFFICIENT_QUOTA_CODE
      end

      def headers
        {
          'Authorization' => "Bearer #{@config.openai_api_key}",
          'OpenAI-Organization' => @config.openai_organization_id,
          'OpenAI-Project' => @config.openai_project_id
        }.compact
      end

      def maybe_normalize_temperature(temperature, model)
        Temperature.normalize(temperature, model)
      end

      class << self
        def capabilities
          OpenAI::Capabilities
        end

        def configuration_options
          %i[
            openai_api_key
            openai_api_base
            openai_organization_id
            openai_project_id
            openai_use_system_role
          ]
        end

        def configuration_requirements
          %i[openai_api_key]
        end
      end
    end
  end
end
