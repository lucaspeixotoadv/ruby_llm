# frozen_string_literal: true

module RubyLLM
  # Custom error class that wraps API errors from different providers
  # into a consistent format with helpful error messages.
  class Error < StandardError
    attr_reader :response

    def initialize(response = nil, message = nil)
      if response.is_a?(String)
        message = response
        response = nil
      end

      @response = response
      super(message || response&.body)
    end
  end

  # Error classes for non-HTTP errors
  class ConfigurationError < StandardError; end
  class PromptNotFoundError < StandardError; end
  class InvalidRoleError < StandardError; end
  class InvalidToolChoiceError < StandardError; end
  class ModelNotFoundError < StandardError; end

  # Raised when an embedding request does not make sense on its own terms:
  # an unknown task name, or a title given for a task that does not describe
  # a document. Provider-independent - see RubyLLM::Embedding::Task.
  class InvalidEmbeddingTaskError < StandardError; end

  # Raised when the requested embedding task is meaningful to RubyLLM but the
  # chosen provider or model has no way to honour it. Failing here is
  # deliberate: silently dropping the task would return general-purpose
  # vectors while the caller believes it asked for retrieval-tuned ones.
  class UnsupportedEmbeddingTaskError < StandardError; end

  # Raised when the provider has no endpoint that counts the tokens of a request.
  class UnsupportedTokenCountError < StandardError
    def initialize(provider = nil)
      super(['Counting tokens is not supported', provider && "by #{provider}"].compact.join(' '))
    end
  end

  # Raised when RubyLLM cannot format an attachment for the selected provider.
  class UnsupportedAttachmentError < StandardError
    GUIDANCE = 'Consider using a model that supports this attachment type.'

    def initialize(type = nil)
      message = 'Unsupported attachment type'
      message = "#{message}: #{type}" if type
      super("#{message}. #{GUIDANCE}")
    end
  end

  # Error classes for different HTTP status codes
  class BadRequestError < Error; end
  class ForbiddenError < Error; end
  class ContextLengthExceededError < Error; end
  class OverloadedError < Error; end
  class PaymentRequiredError < Error; end
  class RateLimitError < Error; end
  class ServerError < Error; end
  class ServiceUnavailableError < Error; end
  class UnauthorizedError < Error; end

  # Raised when the provider answers but declines the request: Anthropic's
  # `stop_reason: "refusal"`, a 200 whose turn carries no usable answer.
  # `category` is what the provider says the refusal was about, when it says.
  class RefusalError < Error
    attr_reader :category

    def initialize(response = nil, message = nil, category: nil)
      @category = category
      super(response, message)
    end
  end
end
