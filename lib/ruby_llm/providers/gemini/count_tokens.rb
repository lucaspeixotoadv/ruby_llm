# frozen_string_literal: true

module RubyLLM
  module Providers
    class Gemini
      # Counts the input tokens of a request with `models/{model}:countTokens`.
      module CountTokens
        def counts_tokens?
          true
        end

        def count_tokens_url(model:)
          "models/#{model.id}:countTokens"
        end

        # The `generateContent` body of the completion, whole: the instruction,
        # tools, tool config and generation config (schema, thinking) all count.
        # `contents` and `generateContentRequest` exclude each other, so the
        # request goes in the second, which carries the system instruction.
        def render_count_tokens_payload(messages, tools:, model:, tool_prefs:, schema:, thinking:) # rubocop:disable Metrics/ParameterLists
          request = render_payload(messages, tools:, tool_prefs:, temperature: nil, model:, schema:, thinking:)
          { generateContentRequest: request.merge(model: "models/#{model.id}") }
        end

        def parse_count_tokens_response(response)
          read_token_count(response, 'totalTokens')
        end
      end
    end
  end
end
