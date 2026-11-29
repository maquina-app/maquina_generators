# Single read-only entry point the agent tooling (bin/failures and the MCP
# server) calls into. Keeping the surface here means bin/ and MCP stay thin and
# always return the same shapes.
#
# Read-only by design: nothing here mutates the errors or queue databases.
class FailureTriage
  # The filters narrow to the errors one user or account hit (see
  # ErrorsQuery.unresolved).
  def self.overview(limit: ErrorsQuery::DEFAULT_LIMIT, user_id: nil, account_id: nil, since: nil)
    {
      exceptions: ErrorsQuery.unresolved(limit: limit, user_id: user_id, account_id: account_id, since: since),
      generated_at: Time.current
    }
  end

  def self.exception(fingerprint)
    ErrorsQuery.find(fingerprint)
  end

  def self.top(limit: ErrorsQuery::TOP_LIMIT)
    {top_exceptions: ErrorsQuery.top(limit: limit)}
  end
end
