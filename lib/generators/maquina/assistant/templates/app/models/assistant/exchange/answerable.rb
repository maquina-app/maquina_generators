# Checks 3 and 4: the agent answers with read-only tools only, and its answer is
# shown only if Assistant::Reply finds it grounded: every source cited was read
# this turn, every link is the app's, every placeholder was issued. Anything
# else is replaced by fixed text.
module Assistant::Exchange::Answerable
  extend ActiveSupport::Concern

  def answer!
    agent = AssistantAgent.new(user:, vault:)
    response = thread_for(agent).prompt(prompt_text) do |event, payload|
      case event
      when :tool_call then record_tool(payload.name)
      when :usage then count_tokens(payload[:tokens])
      end
    end

    reply = Assistant::Reply.new(response.content)
    if reply.grounded?(read: agent.sources, vault:)
      update!(verdict: :answered, answer: reply.blocks, sources: reply.sources)
    else
      update!(verdict: reply.readable? ? :no_source : :failed)
    end
  rescue => error
    Rails.error.report(error, handled: true, context: {assistant_exchange_id: id})
    update!(verdict: :failed)
  ensure
    broadcast_exchange
  end

  # Sends the question to support as a problem report, with its placeholders
  # filled back in: support reads it inside the app.
  # Only a question the assistant couldn't answer, and only once.
  def hand_off!
    return unless hand_off?

    with_lock do
      return unless hand_off?

      message = I18n.t("assistant.handoff.message", question: vault.fill(question))
      user.problem_reports.create!(message: message.first(::ProblemReport::MESSAGE_LIMIT), path:)
      update!(verdict: :handed_off)
    end
  end

  # Whether support's card is offered: the app has problem reports, and the
  # assistant couldn't answer.
  def hand_off? = defined?(::ProblemReport).present? && (no_source? || failed? || stalled?)

  private

  # One Nexo thread per user. Two first questions at once both try to create
  # it; the loser finds it.
  def thread_for(agent)
    Nexo::Session.new(agent, "user-#{user_id}")
  rescue ActiveRecord::RecordNotUnique
    Nexo::Session.new(agent, "user-#{user_id}")
  end

  # The date and time come along so "hoy" or "mañana" mean the user's day, not
  # whatever the model last learned; Time.zone is the app's, or the account's
  # where the answer runs in it.
  def prompt_text
    JSON.generate({now: Time.current.strftime("%A %Y-%m-%d %H:%M"), time_zone: Time.zone.tzinfo.name,
                   page:, on_screen: context["on_screen"], errors: context["errors"], question:,
                   locale: I18n.locale}.compact_blank)
  end

  def record_tool(name)
    tools << name
    Turbo::StreamsChannel.broadcast_append_to [user, :assistant], target: ActionView::RecordIdentifier.dom_target(self, :progress),
      partial: "assistant/progress", locals: {tool: name}
  end
end
