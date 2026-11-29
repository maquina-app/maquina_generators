# Check 2: a small, separate call that sees only the scrubbed question and the
# page, with no tools and no account data, and says what kind of question it
# is. Anything off topic stops here, and so does a reply it can't read (as
# failed, not off topic: a flaky reply mustn't pause the user). The agent
# never runs for either.
module Assistant::Exchange::Gated
  extend ActiveSupport::Concern

  def screen
    message = RubyLLM.chat(model: Assistant.model, provider: Assistant.provider, assume_model_exists: true)
      .with_instructions(Assistant.prompt(:gate))
      .with_temperature(0)
      .ask(JSON.generate(page:, question:))
    count_tokens(message.tokens)
    self.intent = intent_from(message.content)

    case intent
    when nil then update!(verdict: :failed)
    when "off_topic" then update!(verdict: :off_topic)
    when "report" then update!(verdict: :no_source)
    else
      save!
      Assistant::AnswerJob.perform_later(self)
    end
  rescue => error
    Rails.error.report(error, handled: true, context: {assistant_exchange_id: id})
    update!(verdict: :failed)
  end

  private

  def intent_from(content)
    intent = JSON.parse(content.to_s[/\{.*\}/m].to_s)["intent"]
    intent if Assistant::Exchange::INTENTS.include?(intent)
  rescue JSON::ParserError
    nil
  end
end
