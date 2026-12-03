# TAB/Error.rb
# TAB::Error

module TAB
  class Error < RuntimeError
    attr_reader\
      :code,
      :message,
      :body

    def to_s
      "#{self.class} (#{@code}): #{@message}"
    end

    private

    def initialize(code:, message:, body:)
      @code = code
      @message = message
      @body = body
      super(message)
    end
  end

  class APIError < Error; end
  class NotFoundError < Error; end
end
