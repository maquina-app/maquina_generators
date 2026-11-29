require "test_helper"

class Assistant::PurgeJobTest < ActiveJob::TestCase
  test "forgets a quiet conversation's vault and keeps its counts" do
    user = users(:backstage_member)
    vault = user.create_assistant_vault!(entries: {"[[cliente_1]]" => {"kind" => "cliente", "value" => "Acme"}})
    exchange = user.assistant_exchanges.create!(question: "Why [[cliente_1]]?", verdict: :answered, input_tokens: 5)

    travel Assistant::RETENTION + 1.day do
      Assistant::PurgeJob.perform_now
    end

    assert_not Assistant::Vault.exists?(vault.id)
    assert_nil exchange.reload.question
    assert_equal 5, exchange.input_tokens
  end
end
