# Changelog

All notable changes to this project will be documented in this file.

## [Unreleased]

## [0.13.4] - 2026-12-26

### Changed

- `maquina:solid_errors` now adds `gem "solid_errors", "~> 0.12"`. Version 0.12 pages the errors list, 20 at a time, and the views copied before this had no way to reach the second page.

### Fixed

- `maquina:solid_errors` views:
  - The errors list has page links. They come from a new partial, `solid_errors/shared/_pages`, that the occurrences list uses too.
  - Page links carry only the parameters they need. They used to pass the whole of `params` to `url_for`, which reads `host` from it, so a crafted link could point the pager at another site.
  - The page links' `aria-label` is a real attribute (it was written as `aria_label`).
  - "Last seen" is right on SQLite outside UTC: the time arrives as a UTC string and was read as local time.
  - An app generated before this: update the gem, copy `shared/_pages.html.erb`, and port its uses in `errors/index.html.erb` and `occurrences/_collection.html.erb`, plus the `to_datetime` in `errors/_error_card.html.erb`.
- `maquina:clave` sign-in told a visitor which addresses have an account: only those got "We already sent you a code", the cooldown alert, "expired" or "too many tries".
  - A second request, a resend and a wrong, expired or locked code now use the same words for every address (`flash.sessions.code_requested` and `invalid_code`). The unused `flash.sessions` keys are gone.
  - An `email_address` that isn't a string no longer causes a 500 at sign-in.
  - Registration still says when an address is taken.
  - An app generated before this keeps its controllers: port `SessionsController#create`, both `Session::Verification*` controllers and the two locale files by hand.
- `maquina:oauth` resolved a client's host once to check it and again to connect, so a changing DNS answer could lead to a private address. `OauthClient::MetadataFetcher` now connects to the address it checked; port `check_host`, `fetch` and `download`.

## [0.13.3] - 2026-12-26

### Fixed

- `maquina:passkeys` answered a malformed credential with a 500, both when signing in (no session needed) and when adding a passkey. The `webauthn` gem raises `NoMethodError`, `JSON::ParserError` and others on a credential it can't parse, and the controllers rescued only `WebAuthn::Error`.
  - `PasskeyChallenge#reading_passkey_credential` wraps the calls to the gem and turns those errors into `WebAuthn::Error`, so they get the usual 422. A `credential` that is not an object gets a 400.
  - The generated integration test covers both.
  - An app generated before this keeps its controllers, so rerunning the generator would overwrite them: port `passkey_credential_params`, `reading_passkey_credential` and its uses in both `PasskeysController`s by hand.

## [0.13.2] - 2026-12-09

### Fixed

- `maquina:mcp` now accepts the legacy MCP `initialize` handshake (`2025-11-25` / `2025-06-18`). Claude Desktop and claude.ai connectors still open with it, and the 404 the server gave it showed as "Couldn't find an MCP server at this URL", before sign-in.
  - A request is legacy when it is `initialize`, or names a legacy `MCP-Protocol-Version` header without a `params._meta` version (`McpController::LEGACY_VERSIONS`).
  - `initialize` needs a token, so an unsigned client gets the 401 challenge that starts OAuth. `ping`, `tools/list` and `tools/call` use the same tools and scopes with plain results; no session id is issued. `2026-07-28` requests are unchanged.
  - The conformance test covers the legacy handshake.
  - An app generated before this keeps its customized controller, so rerunning the generator would overwrite it: port `LEGACY_VERSIONS`, `legacy_request?`, `handle_legacy_rpc`, `legacy_initialize` and `render_result`'s `@legacy` branch by hand (Fragua #547, Orvo #199).

## [0.13.1] - 2026-11-29

### Fixed

- `maquina:assistant`'s prompts, after a run against the real model (DeepSeek V4.1 Flash on Ollama Cloud):
  - The classifier refused a question about the user's own permissions as off topic. `gate.md` now says questions about their role, access, or who can grant it are about the app.
  - Asked something an earlier answer in the conversation covered, the agent answered from that history without reading its sources again, and the answer check refused it. `instructions.md` now asks for the sources to be read for every question.
  - The agent wrote Markdown (`**bold**`), which the panel shows as typed. `instructions.md` now asks for plain text.

## [0.13.0] - 2026-11-29

### Added

- `maquina:assistant` generator: an in-app help assistant on Nexo and ruby_llm. Signed-in users ask how to do something, why the app won't let them, or what a message means.
  - Five checks, each failing closed:
    - intake limits and placeholders for every name and identifier, kept in an encrypted per-user vault;
    - a classifier call that stops off-topic questions before the agent;
    - a read-only agent whose only sources are the guide and the app's tools;
    - an answer check: cited sources read this turn, links only to the guide or given records, only issued placeholders;
    - per-account counts and a switch in the backstage.
  - Defaults to Ollama Cloud with DeepSeek V4.1 Flash (`--provider`, `--model`). The key goes in credentials.
  - Needs maquina-components 0.8.2 or later: the panel is a drawer rendered from the layout, and earlier versions put the page inside its close button.
  - Panel in a maquina_components drawer, answers over Turbo Streams, hand-off to `maquina:problem_reports`, a daily purge after 30 days quiet, EN/ES copy, and tests that script the model with `RubyLLM::TestHelper`.
  - The panel shows each answer's steps and sources:
    - chips for the tools it ran and the guide pages it read;
    - a "Sources:" line linking each guide section it cites.
  - An off-topic refusal offers suggested questions (`assistant.exchange.suggestions`, empty until the app adds some).
  - A question the assistant couldn't answer, or one asking to report something, gets a confirm card that quotes it; nothing goes to support without its button.
  - Under the box, the panel shows the character count and today's questions, including the off-topic ones.
  - A Beta badge sits beside the title.
  - The agent's message carries the current date and time and the time zone (`now`, `time_zone`), and its instructions say to take "today" or "tomorrow" from there, never from what the model remembers.
  - The backstage adds a "sent to support" count per account, and the pages asked about most with how many went unanswered.
- `maquina:assistant_tool NAME`: adds a read-only tool for the assistant, with its test.

## [0.12.0] - 2026-11-28

### Added

- `maquina:problem_reports` generator: signed-in users report a problem, and the backstage lists the reports.
  - A `ProblemReport` belongs to its user (and account) and keeps the message, the page path without its query, the request id and the user agent.
  - When a report is made, it copies the fingerprints of the errors Solid Errors recorded for that user in the 30 minutes before. That relies on 0.11's error context.
  - The report page is rate limited, and its form partial also fits in a dialog.
  - The backstage gets a Reports tab: open and resolved lists, a page per report that names the reporter, and resolve or reopen. The generator needs the app's sign-in and puts the backstage behind it.
  - It ships English and Spanish locales and host-app tests.
- A fifth MCP sibling: `list_problem_reports` and `get_problem_report`, plus `resolve_problem_report` with `--mcp-write`. They are admin only and return ids, never a name or an email. Install order does not matter, as with the other siblings.

## [0.11.1] - 2026-11-28

### Fixed

- The Rack::Attack code the generators write passes Standard in the host app.
  - `maquina:csp_reports`' and `maquina:passkeys`' throttles dropped parentheses that `Style/RedundantParentheses` flags.
  - `maquina:rack_attack`'s route check rescues with a bare `rescue`, which `Style/RescueStandardError` asks for.
  - A test assembles the initializer the way an app ends up with it and runs Standard over it. The repo's own lint never sees these snippets, because they are strings in the generators.

## [0.11.0] - 2026-11-28

### Added

- Request error context. `maquina:solid_errors` writes `config/initializers/error_context.rb`, a Rails error reporter middleware that tags every error Solid Errors records with its `request_id`, `method`, `path`, `user_id` and `account_id` (ids only, never an email).
  - It reads `Current` when the error is reported, so it sees a `Current.account` set late by a tenant scope. It also covers jobs and controllers that do not inherit `ApplicationController`.
  - Context passed to `Rails.error.report` or `set_context` wins.
- `list_failures` (the MCP tool and the stdio `bin/failures-mcp` one) takes `user_id`, `account_id` and `since`, and each failure carries its `request` context.
  - The JSON context is matched in Ruby over at most 5,000 recent occurrences (seven days by default with a user or account), so there is no engine-specific SQL.
  - Its tests go in their own host-app file, `test/models/mcp/tools/solid_errors_filters_test.rb`.
- `maquina:error_context` generator: brings an app installed before 0.11 up to date without rerunning `maquina:solid_errors`, which overwrites customized views, the layout and the initializer.
  - It adds the initializer.
  - It replaces `errors_query.rb`, `failure_triage.rb`, `list_failures_tool.rb` and `mcp/tools/solid_errors.rb` only when they are byte for byte what 0.10.0 wrote (either `--mcp-write` variant). An edited file is kept and named.
- `maquina:oauth`, `maquina:mcp`, `maquina:passkeys` and the backstage sign-in run on the Rails authentication generator's sign-in (`maquina:registration`) as well as on Clave. `maquina:app` takes `--passkeys` and `--mcp` with `--auth registration`.
  - With Rails' sign-in, the backstage and the admin-only MCP tools open to admins of an account whose `allow_backstage` is on.
  - The generators add `allow_backstage` as a column (boolean, off by default), and a `User#backstage_access?` that an app already defines is kept.
  - Signing up makes you the admin of your own account, so the flag, set from the console, is what keeps them closed.
  - Fixtures carry a `password_digest`, and a `role` only when the `User` has the role enum.
  - The generated tests drop what has no counterpart, such as blocking and the backstage email list.

### Changed

- OAuth tokens and authorization codes check `Mcp.enabled_for?(user)` instead of `user.blocked?`.
  - On Clave, `enabled_for?` turns a blocked user away first, so behavior is the same.
  - The gate lives in `app/models/mcp.rb`, which is written once and owned by the app, so rerunning `maquina:oauth` no longer brings back a check the app replaced.
  - A token whose user is behind an off feature flag no longer authenticates.
- The passkey sign-in reads its own `flash.passkeys.signed_in` and `flash.passkeys.rate_limited` instead of Clave's `flash.sessions.create.success` and `flash.general.rate_limited`.
- The passkeys generator puts `webauthn_id` before the end of a `User` with no `private` section.

### Fixed

- `maquina:registration` gives the user fixtures Rails' authentication generator writes (`one`, `two`) the `one` account, which it adds to `accounts.yml`. `users.account_id` is NOT NULL, so every test that loaded fixtures failed on a new app.
- `maquina:registration`'s sign-in and sign-up pages show the flash. Rails' `SessionsController` and `PasswordsController` report there, so a wrong password, a sent reset and a reset password showed nothing, and three of Rails' own `PasswordsControllerTest` tests failed.
- Rerunning a dashboard generator (`solid_errors`, `mission_control_jobs`, `security`) on the sign-in no longer asks to overwrite the initializer or controller the backstage sign-in converted. With stdin open, the run used to wait there forever.

## [0.10.0] - 2026-11-08

### Added

- `maquina:oauth` generator: OAuth 2.1 sign-in for AI clients on top of `maquina:clave`, which it requires.
  - Clients identify themselves with a Client ID Metadata Document (an `https` `client_id` URL). There is no dynamic registration and no client secret, and PKCE is `S256` only.
  - **What it installs:**
    - `OauthClient`, `OauthAuthorizationCode` (10 minutes, single use) and `AccessToken` (1-hour access token, rotating refresh token, `read`/`write` scopes, only digests stored), with their migrations.
    - Discovery at `/.well-known/oauth-authorization-server` and `/.well-known/oauth-protected-resource/mcp`.
    - A consent screen at `/oauth/authorize`, plus `POST /oauth/token` and `POST /oauth/revoke`.
    - A Connected apps page at `/settings/connected_apps` (`--prefix` to change) to see and revoke clients.
    - `app/models/mcp.rb` with `Mcp.enabled_for?(user)`, owned by the app. `--flag NAME` gates it on `credentials.features.<name>` or `ENV["<NAME>"]`.
    - EN/ES locales, fixtures, a test helper and tests for PKCE, code reuse and expiry, refresh rotation, `resource`, `iss` and the return-to after sign-in.
  - **Security choices:**
    - The metadata fetcher refuses non-`https` URLs, literal IPs, hosts that resolve to loopback, private, link-local, unspecified (`0.0.0.0`, `::`) or `100.64.0.0/10` addresses, redirects, bodies over 16 KB and responses slower than 3 seconds.
    - An unknown client or an unlisted `redirect_uri` gets an error page, never a redirect.
    - Rack::Attack exempts `/mcp` and `/oauth/token` from the per-IP throttle and flood ban, and adds an `oauth/token/client` throttle.
    - No token, code or `Authorization` header is ever logged.
- `maquina:mcp` generator: a standalone MCP server at `POST /mcp` (protocol `2026-07-28`, plain HTTP, no SSE or sessions), signed in through `maquina:oauth`, which it requires. It adds no gem.
  - `McpController` and `McpAuthenticatable` check the bearer token and its `resource`, enforce the `Mcp-Method`/`Mcp-Name` headers and the protocol version, and rate-limit to 120 requests per minute per token.
  - A hand-written CORS middleware in `config/initializers/mcp_cors.rb`.
  - A tool registry in `app/models/mcp/` that checks arguments against each tool's schema, refuses write tools to a `read` token with 403 `insufficient_scope`, and shows admin-only tools only to people on the backstage list (`User#backstage_access?`, `backstage.emails` in credentials), which `maquina:mcp` adds to the user model. An account's `admin` role is not enough: registration makes everyone who signs up the admin of their own account, and these tools read every account's data.
  - A `whoami` tool, a test helper, an end-to-end flow test and a conformance test.
  - The post-install message prints the Connected apps path and the `npx @modelcontextprotocol/inspector` check against `http://localhost:3000/mcp`.
- `maquina:mcp_tool NAME [arg:type ...] [--write]` generator: adds a tool's schema, a method stub and a test to `app/models/mcp/tools/app.rb`. Types are `string`, `integer`, `number`, `boolean` and `enum[a,b]`; a `?` suffix makes an argument optional.
- Admin-only MCP tools from the operational generators, written when `maquina:mcp` is installed:
  - `maquina:solid_errors`: `list_failures`, `get_failure`, `top_exceptions`.
  - `maquina:solid_queue`: `queue_status`, `list_failed_jobs`, `get_failed_job`, and `retry_failed_job` with the new `--mcp-write` option.
  - `maquina:security`: `recent_blocks`, `security_summary`.
  - `maquina:csp_reports`: `list_csp_reports`, `csp_report_summary`.
  - The install order does not matter: `maquina:mcp` run later backfills the tools for every sibling it finds (the read-only Solid Queue variant).
- `--mcp` and `--mcp-flag NAME` options for `maquina:app`. They run `maquina:oauth` and `maquina:mcp` after `maquina:security` and `maquina:passkeys`, so the Rack::Attack rules and the admin tools land.
  - `--mcp` needs `--auth clave` and stops before changing anything without it.
  - The README and post-install message point to `/settings/connected_apps` and the MCP Inspector.
- The backstage behind the app's Clave sign-in. When Clave is installed, `maquina:solid_errors`, `maquina:mission_control_jobs` and `maquina:security` replace the shared Basic Auth login.
  - `BackstageController` includes `Authentication`. Signed out, a page redirects to the sign-in, with a 303 for PATCH/PUT/DELETE so the engines' Resolve and Discard are not re-sent. Signed in but not listed, it is a 404.
  - `User.backstage_emails` and `User#backstage_access?`: an unblocked user whose email is listed under `backstage.emails` in credentials.
  - The Basic Auth comes out of the overview, the Security page and both engines' initializers. A generator run later keeps the sign-in, and a file changed by hand keeps its Basic Auth and is named in the post-install message.
  - A generated `test/integration/backstage_access_test.rb` with `backstage_operator` and `backstage_member` fixtures.
  - Apps without Clave, including `maquina:registration` apps, keep Basic Auth.
- MCP write tools, behind `--mcp-write` and the `write` scope, each logged with the user's id:
  - `maquina:solid_errors`: `resolve_failure`.
  - `maquina:solid_queue`: `discard_failed_job`, next to `retry_failed_job`.
  - `maquina:security`: `unban_address`, which refuses anything but one IP address.
- `Rack::Attack.unban!(ip)` in the `maquina:rack_attack` rules: lifts the scanner and flood bans and clears their strike counts. `maquina:security --mcp-write` adds it to an initializer written before it existed.
- The generated MCP tool tests call each tool as an operator with real errors, failed jobs and refusals, not only check who can see it.
- `maquina:rack_attack` installs a **route guard**: a scanner rule stands down when the app itself routes the path, so a broad pattern cannot break a real route. The route table is read once, on the first request, and cached.
  - A path with a format Rails knows counts as the route without it: `/service-worker.js` is the app's `/service-worker(.:format)`, so visitors are not banned for loading it. `/login.php` is still not `/login`.
  - A root catch-all (`/*path`), even one constrained to JSON, is left out of the comparison, so the app's other routes stay protected.
  - A dynamic segment at the root (`/:slug`) does not count as "the app routes this": it matches every single-segment path, and `/.env` would look like the app's own page.
  - The `/graphql` pattern is only refused when the app does not serve GraphQL.

### Changed

- `maquina:solid_errors` copies `ErrorsQuery`, `FailureTriage` and `ErrorRedactor` into `app/agents/` when MCP is installed, even without `--agent`, because its MCP tools use them. `--agent`, `bin/failures` and `bin/failures-mcp` are unchanged.
- `maquina:solid_queue` copies `ErrorRedactor` into `app/agents/` when MCP is installed, to redact job arguments.
- The admin navigation's tab strip scrolls sideways on a phone, and "Back to app" shrinks to its icon there.
- Security uses a shield icon in the admin navigation, the overview and the app home page. maquina-components ships no shield, so the SVG is inline.
- `maquina:rack_attack` and `maquina:security` install a much wider scanner-path list, and a route guard that keeps it from breaking the host app.
  - The list names what a modern scanner reaches for first, not just the classic targets: cloud provider credentials (`service-account.json`, `firebase-adminsdk.json`), container runtime internals (`/var/run/secrets/...`, `/proc/self/environ`), infrastructure as code (`docker-compose.yml`, `terraform.tfstate`), bare secret files (`secrets.json`, `credentials.json`), dev-server artefacts (`__vite_rsc_findSourceMapURL`, `/@fs/...`), source maps, dotfile credentials and encoded path traversal.
  - Measured against 30,703 refused requests collected from five production apps, the list names 5.2% of the observed attack traffic before and 58.7% after.
  - The path is unhidden before it is matched, so `/api/orders/..%2Fadmin/config.json` is caught like `/api/orders/../admin/config.json`.
  - A public key is not a private key: `/public_key.pem` and `/pubkey.pem` are still served.

### Removed

- `maquina:solid_errors --mcp_http` and the `FailuresMcpController` it generated at `<prefix>/failures/mcp` behind backstage Basic Auth. The OAuth-backed server is now the only internet-facing MCP surface. Apps generated with it keep their files, which go on working until you delete them. Use `maquina:mcp` instead: with it installed, `maquina:solid_errors` gives admins the same failure tools.

### Fixed

- `maquina:rack_attack` and `maquina:security` no longer refuse a name that only starts like a scanner path. Most of the scanner patterns had no end, so `/routes-mx`, `/status-page`, `/jobs`, `/files-mx` and `/pma-transportes` were scanner paths, and three such requests banned the address for a week. The route guard can't help an app that serves tenants or handles from the root, because a dynamic root segment doesn't count as the app's own.
  - Names now match as whole path segments: `/status`, `/status/x` and `/status.json` are scanner paths, and `/status-page` isn't.
  - An app with tenants at the root should also reserve these names, or an account called exactly `status` is still refused.
  - Existing apps keep their copy of `rack_attack.rb`, so they need this change applied by hand.
- `bin/failures` and `bin/failures-mcp` (`--agent`) work, and so do the new Solid Errors MCP tools. `ErrorsQuery` read `occurrences_count` and `recent_occurrence`, which Solid Errors' models do not have (its dashboard selects them as SQL aliases): `top_exceptions` raised on every call, and `list_failures` and `get_failure` raised once any error was stored. Occurrence counts and last-seen times are now counted with grouped queries, and `list_failures` orders by the most recent occurrence.
- The Solid Errors detail page no longer raises on an error with more than 10 occurrences. A "Clean Old Occurrences" button called a route that never existed, so the button is gone.
- The Mission Control job filters submit. They called `form#debouncedSubmit`, which Mission Control doesn't define; they now call `form#submit` when a field changes.
- Long job arguments and error text wrap, so a long failure no longer pushes Retry and Discard off the page: `overflow-wrap-anywhere` isn't a Tailwind class (`wrap-anywhere`, Tailwind 4.1+, is), the job table's cells needed `whitespace-normal` to override the table's `whitespace-nowrap`, and `block` was turning `line-clamp-2` off.
- The Solid Errors detail page's header buttons wrap instead of running off the card on a phone.
- The gem no longer ships the scratch files its own generator tests write to `test/tmp`.

## [0.9.0] - 2026-10-19

### Added

- `--passkeys` option for `maquina:app`. It runs `maquina:passkeys` after `maquina:security`, so the `passkey/ip` throttle lands in the Rack::Attack rules.
  - It needs `--auth clave` and stops before changing anything without it.
  - The development passkey origin follows `--port`.
  - The home page, README and post-install message point to `/passkeys`.

## [0.8.1] - 2026-10-14

### Fixed

- `maquina:passkeys`:
  - The Remove button on `/passkeys` was red text on a red fill. It now uses the ghost variant, so the red text sits on a transparent background.
  - Renaming a passkey redirects with 303, the same as removing one.
  - The `passkey/ip` Rack::Attack throttle counts the client address Rails resolves through trusted proxies (`action_dispatch.remote_ip`), not `req.ip`. Behind kamal-proxy, Thruster or Cloudflare, `req.ip` is the proxy, so every visitor shared one bucket.

## [0.8.0] - 2026-10-14

### Added

- `maquina:passkeys` generator: passkey (WebAuthn) sign-in on top of `maquina:clave`, which it requires. The email code stays as the way in without a passkey.
  - **What it installs:**
    - The `webauthn` gem, used only to verify the ceremonies.
    - `config/initializers/webauthn.rb`.
    - The `Passkey` model and `User#webauthn_id`.
    - Sign-in endpoints (`POST /session/passkey_challenge`, `POST /session/passkey`) that ask for no email.
    - A `/passkeys` page to add, rename and remove passkeys.
    - Two Stimulus controllers built on the browser's own WebAuthn JSON helpers (`parse*OptionsFromJSON`, `toJSON()`); `@github/webauthn-json` is archived, so there is no JavaScript dependency.
    - A passkey button and autofill (conditional mediation) on the sign-in page.
    - EN/ES locales and a `passkey/ip` Rack::Attack throttle.
    - A `WebAuthn::FakeClient` test helper and an integration test covering the flow.
    - The passkey UI is rendered visible and refreshed on `turbo:morph`, so a morph refresh can't leave it hidden.
    - Sign-in and sign-in-again redirects are full page loads, so the flash survives and the new session gets a fresh CSRF token.
  - **Security choices:**
    - Every ceremony requires user verification, both in the options and in `verify`.
    - Challenges live in the session, are removed before verification, and expire after 5 minutes.
    - The returned user handle must match the passkey's owner, and blocked users are refused.
    - A signature counter that goes backwards is refused.
    - Adding or removing a passkey needs a sign-in from the last 30 minutes, so a stolen session cookie cannot plant a passkey that outlives it.
    - Production refuses to boot while the relying party is still `localhost`.
  - Every step is idempotent, and anything the generator cannot place safely is listed after the install.

### Fixed

- `maquina:clave --skip-registration` no longer links the sign-in page to `new_registration_path`. That route doesn't exist without sign-up, so the page raised. The link is now generated only along with the sign-up flow.

## [0.7.0] - 2026-10-14

### Added

- `maquina:csp_reports` generator -- a Content Security Policy violation report endpoint on top of `maquina:security`, in one command. Adds `CspReportsController` (`POST /csp-reports` by default, `--path` to change it; an API controller with no session or CSRF; both the legacy `report-uri` and the Reporting API body shapes; 64 KB cap), `Security::CspViolation` and `Security::CspViolationReport`, a `db/security_migrate` migration plus the table in `db/security_schema.rb`, a daily purge in `config/recurring.yml`, and a section on the backstage Security page. Reported URLs lose their query and fragment, and browser-extension violations are dropped. It points the policy's `report_uri` at the endpoint (no `report-to`, which switches Chrome to the batched Reporting API), gives anonymous requests a nonce (Rails' session-id nonce is empty without a session), takes the endpoint out of the general Rack::Attack throttle and caps it at 100 per 5 minutes per IP. Every step is idempotent, and anything it cannot place safely is listed after the install instead of being forced.

### Security

- `maquina:clave` encrypts the sign-in code at rest (`encrypts :code` on `EmailVerification`) and checks it in constant time through `EmailVerification#code_matches?` (`secure_compare`) in both the session and registration verification controllers, instead of comparing with `!=`. The generator writes Active Record encryption keys into `config/credentials.yml.enc` when they are missing; without a master key it tells you to run `bin/rails db:encryption:init`. Encrypted rather than digested because the mail goes out through `deliver_later`, whose job reloads the record and must read the code back.

- `maquina:clave` locks a sign-in or sign-up code after 5 wrong guesses (`EmailVerification::MAX_ATTEMPTS`, `#locked?`). Both verification controllers check the lock before the guess, expire the code on the spot and answer `code_locked` (new EN/ES copy), so a code absorbs a bounded number of guesses however many IPs an attacker rotates through.

## [0.6.0] - 2026-09-26

### Added

- `maquina:security` generator -- records every Rack::Attack refusal as a `Security::AbuseEvent` in its own `security` database and shows the last week at `<prefix>/security` behind the backstage Basic Auth (503 until credentials are set): throttled and blocked addresses (banned now, expired or not banned), the scanner paths requested, sign-in throttles, targeted hosts, refusals by day and the latest refusals. Adds the models, `db/security_schema.rb`, the `security:` database entries, a daily purge in `config/recurring.yml`, the controller, layout and views, and a Security tab in the admin navigation.
- `--login-path` option for `maquina:rack_attack`.
- An admin overview at the backstage prefix root (`BackstageDashboardController`, `admin` layout), installed by `maquina:solid_errors`, `maquina:mission_control_jobs` and `maquina:security`. It links each installed dashboard and has a `@metrics` slot for aggregate counts. An Overview tab leads the admin navigation.
- Self-contained Solid Errors mailer templates (`error_occurred.html.erb` / `.text.erb`), so `send_emails` is safe to turn on.

### Changed

- `maquina:rack_attack` now bans instead of only blocking: three scanner paths in 10 minutes bans an IP for 7 days (Fail2Ban), and 600 requests in 5 minutes bans it for 1 day (Allow2Ban). Backup-archive probes (`.zip`, `.sql`, `.tar.gz`, ...) count as scanner paths, sensitive files match anywhere in the path, `/rails/active_storage` is exempt from the scanner rule and the general throttle, and every refusal is logged as an `[ATTACK]` line. The rule names changed from `block-php`/`block-wordpress`/`block-sensitive-files`/`block-scanner-targets` to `fail2ban/scanners` and `allow2ban/flood`.
- `maquina:app` installs `maquina:security` (which brings the Rack::Attack rules) and its `database.yml` has a `security` database.
- The admin navigation of `maquina:solid_errors` and `maquina:mission_control_jobs` links the Security page.
- Solid Errors mounts at `<prefix>/errors` and Mission Control Jobs at `<prefix>/jobs`, instead of `<prefix>/solid_errors` and `<prefix>/mission_control_jobs`. The app generator's home page, README and post-install message use the new paths.
- The admin navigation and overview use icons maquina-components ships with a `class` attribute (`triangle_alert`, `inbox`, `layout_dashboard`), so none renders blank or oversized.

### Fixed

- The README's install line named the gem `maquina_generators`; the gem is `maquina-generators`.

## [0.5.0] - 2026-05-31

### Added

- `--agent` option for `maquina:solid_errors` generator -- read-only AI-agent triage tooling over the errors store: `ErrorsQuery`/`FailureTriage`/`ErrorRedactor` objects, a `bin/failures` JSON runner, and a stdio MCP server (`bin/failures-mcp`) exposing `list_failures`/`get_exception`/`top_exceptions`. Adds `gem "mcp"`. Failed jobs and request exceptions are read from a single sink with sensitive keys redacted before reaching the agent.
- `--mcp-http` option for `maquina:solid_errors` generator (implies `--agent`) -- mounts the read-only MCP tool surface over HTTP at `<prefix>/failures/mcp` behind the existing backstage Basic Auth, so a developer can query a deployed app remotely. Self-disables (503) until backstage credentials are set.
- `ApplicationJob` `around_perform` hook (injected unconditionally by `maquina:solid_errors`) attaching job class, arguments, and id to errors reported to `Rails.error`, so background-job failures appear in the Solid Errors dashboard with replayable context.
- Deploy-agnostic remote-access instructions (ssh / docker / kamal stdio tunneling, HTTP, and offline SQLite snapshot) in the generator post-install.

### Fixed

- Long failed-job error strings and arguments now wrap instead of overflowing in the Mission Control Jobs failed-jobs table and job detail views (`break-words overflow-wrap-anywhere`, with `line-clamp-2` in table cells).
- `maquina:app` now restores the gitignored `config/database.yml` from `config/database.yml.example`: `bin/setup` copies it before `db:prepare`, and (when a GitHub Actions workflow exists) a "Prepare database config" step is injected before the CI test step. Without this, fresh clones and CI ran with no `database.yml` and every Rails task failed.
- `maquina:app` now pins `standard` to `>= 1.54` in the generated Gemfile. The placeholder releases `1.34.0.1`/`1.35.0.1` carry a too-loose `rubocop ~> 1.62` requirement, so bundler backtracks onto them under rubocop version pressure and the resulting `standard` binary refuses to run.
- Documented the generated `.rubocop.yml` as standard.rb's runner bridge (not custom RuboCop rules) with header comments in the file and at the `standard` gem declaration, so downstream guidance and the generator agree.

## [0.4.1] - 2026-03-13

### Added

- Account model and multi-tenancy support to `maquina:clave` generator -- registration creates an Account in a transaction with the first user as admin.
- `belongs_to :account`, `role` enum (member/admin), and `name` validation to the clave User model.
- `delegate :account` to the clave Current model.
- Accounts migration and account/role columns to the users migration in clave generator.

## [0.4.0] - 2026-03-12

### Added

- Custom Tailwind-styled views (41 files) for Mission Control Jobs -- jobs, queues, workers, and recurring tasks dashboards.
- `MissionControlHelper` with `job_status_badge_variant` and `nav_icon_for_section` to the `maquina:mission_control_jobs` generator.
- Custom layout with application/server selection and tab navigation for Mission Control Jobs.
- `--copy-views` option for `maquina:mission_control_jobs` generator (default: true).
- Shared admin navigation bar linking Solid Errors and Mission Control Jobs dashboards, generated by both generators.
- Toast flash messages (`toaster` component + `toast_flash_messages` helper) to both admin layouts.
- `AuthenticationCleanupJob` as a daily recurring task (3am) in Solid Queue configuration.
- `BackstageController` now includes maquina_components helpers in both generators.

### Changed

- Solid Errors layout title from "Solid Errors" to "Admin - Errors".
- Solid Errors index tab styling -- updated spacing, added overflow handling, context-aware empty states.
- Replaced overmind with `bin/dev` across app generator and docs.

## [0.3.0] - 2026-03-04

### Added

- `maquina:registration` generator -- password-based authentication with multi-tenant Account model, user roles (admin/member), and Tailwind-styled registration/login views. Builds on top of the Rails 8 authentication generator.
- `--auth` option for `maquina:app` generator to choose between `none`, `clave`, or `registration` authentication during setup.
- `maquina:app` generator -- full application setup orchestrator with gems, Procfile, config files, environment setup, and sub-generator invocation.
- `maquina:solid_queue` generator -- Solid Queue background job processing setup.

### Fixed

- Bundler environment locking when running `bundle install` from generators.
- Mission Control Jobs configuration timing issues.
- Solid Errors sub-generator initializer conflicts.

## [0.2.0] - 2025-12-20

### Added

- `maquina:rack_attack` generator -- request protection with default security rules.
- `--copy-views` option for `maquina:solid_errors` generator.
- CI workflow for testing and linting.

## [0.1.0] - 2025-11-15

### Added

- `maquina:clave` generator -- passwordless email-code authentication with models, controllers, views, mailer, job, locale files, and migrations.
- `maquina:solid_errors` generator -- error tracking dashboard with HTTP authentication.
- `maquina:mission_control_jobs` generator -- job queue dashboard with HTTP authentication.
- `--skip-views` and `--skip-registration` options for clave generator.
