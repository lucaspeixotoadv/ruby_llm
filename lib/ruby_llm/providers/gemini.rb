# frozen_string_literal: true

module RubyLLM
  module Providers
    # Native Gemini API implementation
    class Gemini < Provider
      include Gemini::Chat
      include Gemini::CountTokens
      include Gemini::Embeddings
      include Gemini::Images
      include Gemini::Models
      include Gemini::Transcription
      include Gemini::Streaming
      include Gemini::Tools
      include Gemini::Media
      include Gemini::CachedContents

      # Google answers 429 RESOURCE_EXHAUSTED when a project reaches its spending
      # cap or its prepaid credits run out. The free tier per-minute limits answer
      # 429 as well, and also say "check your plan and billing details", so only
      # the wording of the two billing cases counts.
      BILLING_EXHAUSTED_PATTERNS = [
        /spending cap/i,
        /prepayment credits are depleted/i
      ].freeze

      def api_base
        @config.gemini_api_base || 'https://generativelanguage.googleapis.com/v1beta'
      end

      # The function response turn places every attachment itself: inside the
      # function response where the model takes it (Gemini 3), beside it where
      # it does not. See `Gemini::Tools#format_tool_result`.
      def tool_results_carry_attachments?
        true
      end

      def billing_exhausted?(response)
        error_message_matches?(response, BILLING_EXHAUSTED_PATTERNS)
      end

      def headers
        {
          'x-goog-api-key' => @config.gemini_api_key
        }
      end

      class << self
        def capabilities
          Gemini::Capabilities
        end

        def configuration_options
          %i[gemini_api_key gemini_api_base]
        end

        def configuration_requirements
          %i[gemini_api_key]
        end
      end
    end
  end
end
