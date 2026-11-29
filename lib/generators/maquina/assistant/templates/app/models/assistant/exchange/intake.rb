# Check 1, in the app: the limits, and every name and identifier swapped for a
# placeholder before anything leaves it.
module Assistant::Exchange::Intake
  extend ActiveSupport::Concern

  def receive(question, page: nil, record: nil, errors: [])
    question = question.to_s.squish
    self.limit_reason = limit_for(question)
    self.verdict = :limited if limit_reason
    # The page is the client's word: only a controller#action shape gets through.
    self.page = page if page.to_s.match?(self.class::PAGE)
    self.question = vault.scrub(question.first(Assistant::MAX_QUESTION))
    self.context = {"on_screen" => on_screen(record), "errors" => screen_errors(errors)}.compact_blank
    # The vault's clock is the conversation's: Assistant::PurgeJob forgets it
    # once it has gone quiet.
    vault.touch
  end

  private

  def limit_for(question)
    return "empty" if question.blank?
    return "too_long" if question.length > Assistant::MAX_QUESTION

    asked, off_topic = user.assistant_exchanges.asked_today
    if asked >= Assistant::DAILY_QUESTIONS then "daily"
    elsif off_topic >= Assistant::OFF_TOPIC_PAUSE then "paused"
    elsif monthly_tokens >= Assistant::MONTHLY_TOKENS then "budget"
    end
  end

  def monthly_tokens = self.class.where(account_id: user.account_id).this_month.sum(self.class::TOKENS)

  def screen_errors(errors)
    Array(errors).first(self.class::MAX_ERRORS).map { |error| vault.scrub(error.to_s.squish.first(Assistant::MAX_QUESTION)) }
  end

  # The record the user is looking at, as a placeholder, and only one from
  # their own account.
  def on_screen(record)
    return unless record && record.try(:account_id) == user.account_id

    kind, label = Assistant::Directory.describe(record)
    vault.token_for(kind, label, record:)
  end
end
