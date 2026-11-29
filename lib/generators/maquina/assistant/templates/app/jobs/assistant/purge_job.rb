# Deletes what the assistant keeps about a conversation once it has gone quiet
# for Assistant::RETENTION: the user's thread and the vault of placeholders.
# Exchanges stay for the counts, without their question or answer.
class Assistant::PurgeJob < ApplicationJob
  def perform
    stale = Assistant::Vault.where(updated_at: ...Assistant::RETENTION.ago)
    Chat.where(agent_name: AssistantAgent.name, instance_id: stale.pluck(:user_id).map { "user-#{it}" }).destroy_all
    stale.delete_all

    Assistant::Exchange.where(created_at: ...Assistant::RETENTION.ago).where.not(question: nil)
      .update_all(question: nil, context: {}, answer: [])
  end
end
