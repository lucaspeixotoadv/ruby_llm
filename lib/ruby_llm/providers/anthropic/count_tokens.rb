# frozen_string_literal: true

module RubyLLM
  module Providers
    class Anthropic
      # Counts the input tokens of a request with `POST /v1/messages/count_tokens`.
      module CountTokens
        # What only shapes the generation, and the endpoint does not take.
        GENERATION_ONLY_FIELDS = %i[max_tokens stream temperature].freeze

        def counts_tokens?
          true
        end

        def count_tokens_url(model:) # rubocop:disable Lint/UnusedMethodArgument
          'v1/messages/count_tokens'
        end

        # The Messages payload of the completion, without the generation fields.
        def render_count_tokens_payload(messages, tools:, model:, tool_prefs:, schema:, thinking:) # rubocop:disable Metrics/ParameterLists
          render_payload(
            messages, tools:, tool_prefs:, temperature: nil, model:, stream: false, schema:, thinking:
          ).except(*GENERATION_ONLY_FIELDS)
        end

        def parse_count_tokens_response(response)
          read_token_count(response, 'input_tokens')
        end
      end
    end
  end
end
