# MCP tool: the agent's entry point. Lists unresolved errors (request failures
# and failed jobs alike), most recent first, with redacted job context where
# present.
class ListFailuresTool < MCP::Tool
  tool_name "list_failures"
  description "List unresolved application errors, most recent first. Covers both " \
    "request exceptions and failed background jobs; job failures include their " \
    "class and redacted arguments, request errors who and where they happened. " \
    "Pass user_id or account_id to see only what that user or account hit. " \
    "Use this first, then get_exception for detail."

  input_schema(
    properties: {
      limit: {type: "integer", description: "Max errors to return (default 25)."},
      user_id: {type: "integer", description: "Only errors this user hit."},
      account_id: {type: "integer", description: "Only errors hit inside this account."},
      since: {type: "string", description: "ISO 8601 time; only errors seen after it (default 7 days ago with user_id or account_id)."}
    }
  )

  def self.call(limit: ErrorsQuery::DEFAULT_LIMIT, user_id: nil, account_id: nil, since: nil, server_context: nil)
    payload = FailureTriage.overview(limit: limit, user_id: user_id, account_id: account_id, since: since && Time.iso8601(since))
    MCP::Tool::Response.new([{type: "text", text: JSON.pretty_generate(payload)}])
  end
end
