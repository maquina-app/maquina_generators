class Assistant::AnswerJob < ApplicationJob
  # One answer at a time per user: they share one Nexo thread.
  limits_concurrency to: 1, key: ->(exchange) { exchange.user }, duration: 5.minutes if respond_to?(:limits_concurrency)

  def perform(exchange)
    exchange.answer! if exchange.pending?
  end
end
