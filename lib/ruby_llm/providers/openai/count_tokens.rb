# frozen_string_literal: true

module RubyLLM
  module Providers
    class OpenAI
      # Counts the input tokens of a request with `POST /responses/input_tokens`.
      #
      # The gem completes through Chat Completions, and this endpoint takes the
      # Responses shape. The payload is rendered once, by the completion's own
      # `render_payload`, and then written in the other shape, so the tools,
      # messages and schema that are counted are the ones that are sent.
      module CountTokens
        SYSTEM_ROLES = %w[system developer].freeze

        def counts_tokens?
          true
        end

        def count_tokens_url(model:) # rubocop:disable Lint/UnusedMethodArgument
          'responses/input_tokens'
        end

        def render_count_tokens_payload(messages, tools:, model:, tool_prefs:, schema:, thinking:) # rubocop:disable Metrics/ParameterLists
          chat = render_payload(messages, tools:, tool_prefs:, temperature: nil, model:, stream: false, schema:,
                                          thinking:)
          instructions, input = responses_input(chat[:messages])

          {
            model: chat[:model],
            instructions: instructions,
            input: input,
            tools: chat[:tools]&.map { |tool| responses_tool(tool) },
            tool_choice: responses_tool_choice(chat[:tool_choice]),
            parallel_tool_calls: chat[:parallel_tool_calls],
            text: responses_text(chat[:response_format]),
            reasoning: chat[:reasoning_effort] && { effort: chat[:reasoning_effort] }
          }.compact
        end

        def parse_count_tokens_response(response)
          read_token_count(response, 'input_tokens')
        end

        private

        # The system messages become `instructions`, the others `input` items.
        def responses_input(chat_messages)
          system, others = chat_messages.partition { |msg| SYSTEM_ROLES.include?(msg[:role]) }
          instructions = system.map { |msg| responses_text_of(msg[:content]) }.join("\n\n")
          [instructions.empty? ? nil : instructions, others.flat_map { |msg| responses_items(msg) }]
        end

        def responses_items(msg)
          case msg[:role]
          when 'tool'
            [{ type: 'function_call_output', call_id: msg[:tool_call_id], output: responses_text_of(msg[:content]) }]
          when 'assistant'
            responses_assistant_items(msg)
          else
            [{ role: msg[:role], content: responses_content(msg[:content], 'input_text') }]
          end
        end

        def responses_assistant_items(msg)
          items = []
          unless msg[:content].nil? || msg[:content].empty?
            items << { role: 'assistant', content: responses_content(msg[:content], 'output_text') }
          end
          Array(msg[:tool_calls]).each do |call|
            items << { type: 'function_call', call_id: call[:id], name: call.dig(:function, :name),
                       arguments: call.dig(:function, :arguments) }
          end
          items
        end

        def responses_content(content, text_type)
          return content if content.is_a?(String)

          content.map { |part| responses_part(part, text_type) }
        end

        def responses_part(part, text_type)
          case part[:type]
          when 'text' then { type: text_type, text: part[:text] }
          when 'image_url' then { type: 'input_image', image_url: part.dig(:image_url, :url) }
          when 'file' then { type: 'input_file', filename: part.dig(:file, :filename),
                             file_data: part.dig(:file, :file_data) }
          else raise UnsupportedAttachmentError, part[:type]
          end
        end

        def responses_text_of(content)
          return content.to_s if content.nil? || content.is_a?(String)

          content.filter_map { |part| part[:text] if part[:type] == 'text' }.join("\n")
        end

        # A function tool takes its definition at the top level, and `strict`
        # is on unless it is told off, where Chat Completions has it off.
        def responses_tool(tool)
          function = tool[:function]
          tool.except(:function).merge(function.merge(strict: function.fetch(:strict, false)))
        end

        def responses_tool_choice(choice)
          return choice unless choice.is_a?(Hash)

          { type: choice[:type], name: choice.dig(:function, :name) }
        end

        def responses_text(response_format)
          return unless response_format

          { format: { type: response_format[:type] }.merge(response_format[:json_schema]) }
        end
      end
    end
  end
end
