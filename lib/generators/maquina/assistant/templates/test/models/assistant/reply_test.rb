require "test_helper"

class Assistant::ReplyTest < ActiveSupport::TestCase
  include AssistantTestHelper

  setup { @vault = Assistant::Vault.for(users(:backstage_member)) }

  test "an answer citing what was read, linking to the guide, is grounded" do
    reply = Assistant::Reply.new(answer({paragraph: "Press Invite."}, {link: {text: "Invite your team", to: "invite-your-team"}}, sources: ["invite-your-team"]))

    assert reply.grounded?(read: ["invite-your-team"], vault: @vault)
  end

  test "an answer citing something not read this turn is not" do
    reply = Assistant::Reply.new(answer({paragraph: "Press Invite."}, sources: ["invite-your-team"]))

    assert_not reply.grounded?(read: [], vault: @vault)
    assert reply.readable?
  end

  test "a link outside the guide or a placeholder the vault never issued is not" do
    link = Assistant::Reply.new(answer({link: {text: "x", to: "https://evil.example"}}, sources: ["invite-your-team"]))
    token = Assistant::Reply.new(answer({paragraph: "Ask [[usuario_7]]."}, sources: ["invite-your-team"]))

    assert_not link.grounded?(read: ["invite-your-team"], vault: @vault)
    assert_not token.grounded?(read: ["invite-your-team"], vault: @vault)
  end

  test "text that isn't the agreed JSON is unreadable" do
    assert_not Assistant::Reply.new("Sure! Here's a poem.").readable?
    assert_not Assistant::Reply.new(%({"answer": [{"html": "<b>x</b>"}], "sources": ["a"], "on_topic": true})).readable?
  end
end
