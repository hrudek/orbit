# Calling Executor from the Orbit iOS app

How Orbit reaches Executor's app management (Orbit apps), the `orbit` app (package checks) and the coding agent
apps `t3-code` and `opencode` (complex app builds) on Executor Cloud. Facts marked **verified** were observed on 2026-12-13; the rest comes from
Executor's docs (<https://executor.sh/docs/mcp>, `/docs/mcp-clients`, `/docs/api-keys`,
`/docs/mcp/scoped-connections`, `/docs/mcp/approval-modes`) and the API's OpenAPI document
(<https://api.executor.sh/openapi.json>).

## Identifiers

| | Value |
|---|---|
| MCP endpoint | `https://mcp.executor.sh/mcp` (Streamable HTTP) |
| REST API origin | `https://api.executor.sh` |
| Authorization server | `https://executor.sh/api/auth` |
| Organization | `6a61000f-c2eb-4847-a334-5797c6a906c1`, slug `hrudek` |
| `orbit` app | `app_f9bf8f54-459c-42c0-8bfb-5014618b0f41`, tool path `tools.orbit.validate` |
| Orbit apps | One Executor app each, named `Orbit · <Name>`, slug `orbit-…`; tools `tools.executor.appManagement.*`, `tools.executor.apps.*` |
| `t3-code` app | `app_107ec077-657d-41fc-bc93-8bd3c0a39dc3`, tool paths `tools["t3-code"].*` |
| T3 Code account (input field `accountId`) | `acc_29545390-78df-45dc-bfc2-1e0b27b014a1` |
| `opencode` app | Optional, imported from the OpenAPI document of an `opencode serve` server (`/openapi.json`), tool paths `tools.opencode.*` |

None of these are secrets. Tokens are, and they go only into the Keychain.

## Recommendation

Use **OAuth 2.1 with PKCE and dynamic client registration** against the MCP endpoint, the flow every
MCP client uses, with access to every app: Orbit apps are managed through Executor's own tools
(`tools.executor.*`), which a scoped connection limited to Orbit and T3 Code does not reach. Call
tools with the MCP `call` tool. A personal access token is a quicker start for development, but it
carries all of the owner's permissions and cannot be scoped.

| | OAuth + scoped connection | Personal access token |
|---|---|---|
| Setup | Sign-in sheet once in the app | Owner creates the token in the dashboard and pastes it into Orbit |
| Reach | Only the connection's apps and tools; editable and revocable later | Every app and management tool the owner can use |
| Refresh | `refresh_token` (`offline_access`) | None; optional expiry |
| Endpoints | MCP only (`/mcp?connection=<id>`) | MCP (`/org/<org>/mcp`) and REST (`api.executor.sh`) |

## 1. Sign in (OAuth 2.1, PKCE, DCR)

**Verified**: an unauthenticated request is refused with a pointer to the metadata:

```http
POST /mcp HTTP/2
Host: mcp.executor.sh

HTTP/2 401
www-authenticate: Bearer resource_metadata="https://mcp.executor.sh/.well-known/oauth-protected-resource/mcp?elicitation_mode=model", scope="mcp offline_access"
```

**Verified**: protected resource metadata (`GET https://mcp.executor.sh/.well-known/oauth-protected-resource`):

```json
{ "resource": "https://mcp.executor.sh/mcp", "authorization_servers": ["https://executor.sh/api/auth"],
  "scopes_supported": ["mcp", "offline_access"], "bearer_methods_supported": ["header"] }
```

**Verified**: authorization server metadata (`GET https://mcp.executor.sh/.well-known/oauth-authorization-server`)
gives `authorization_endpoint` `https://executor.sh/api/auth/oauth2/authorize`, `token_endpoint`
`…/oauth2/token`, `registration_endpoint` `…/oauth2/register`, `revocation_endpoint`
`…/oauth2/revoke`, `code_challenge_methods_supported: ["S256"]`,
`token_endpoint_auth_methods_supported` including `none`, grants `authorization_code`,
`refresh_token` and `urn:ietf:params:oauth:grant-type:device_code`.

Read the metadata at runtime instead of hard-coding the endpoints.

**Verified**: dynamic registration accepts a public native client with a private-use URI scheme:

```http
POST https://executor.sh/api/auth/oauth2/register
Content-Type: application/json

{ "client_name": "Orbit iOS", "redirect_uris": ["dev.rudek.orbit:/oauth/executor"],
  "grant_types": ["authorization_code", "refresh_token"], "response_types": ["code"],
  "token_endpoint_auth_method": "none", "scope": "mcp offline_access" }
```

```json
{ "client_id": "<generated>", "token_endpoint_auth_method": "none", "application_type": "native",
  "redirect_uris": ["dev.rudek.orbit:/oauth/executor"], "grant_types": ["authorization_code", "refresh_token"],
  "resources": ["https://mcp.executor.sh/mcp", "https://mcp.executor.sh/mcp?elicitation_mode=browser", "…",
                "https://api.executor.sh/api", "…"] }
```

Register once per install and keep `client_id` in the Keychain. No client secret is issued.

**Verified**: the authorization request redirects (307) to the Executor sign-in and consent page at
`app.executor.sh`. Open it with `ASWebAuthenticationSession` (callback scheme `dev.rudek.orbit`):

```
https://executor.sh/api/auth/oauth2/authorize?response_type=code&client_id=<client_id>
  &redirect_uri=dev.rudek.orbit%3A%2Foauth%2Fexecutor&code_challenge=<S256 of verifier>
  &code_challenge_method=S256&scope=mcp%20offline_access
  &resource=https%3A%2F%2Fmcp.executor.sh%2Fmcp&state=<random>
```

`resource` is `https://mcp.executor.sh/mcp`, one of the registered client's `resources`. The
scoped connection is chosen on the consent page; the grant is bound to it whichever URL the client
posts to later.

On the consent page the owner picks **Organization** (hrudek), **Access** (every app, the
default: web apps call any Executor app through `orbit.executor`; a scoped connection as in 2 limits that) and **Approvals** (see 4). The grant keeps these choices; query parameters
added later never widen them.

The code exchange is standard OAuth (not run, because it needs the owner's consent):

```http
POST https://executor.sh/api/auth/oauth2/token
Content-Type: application/x-www-form-urlencoded

grant_type=authorization_code&code=<code>&redirect_uri=dev.rudek.orbit%3A%2Foauth%2Fexecutor
&client_id=<client_id>&code_verifier=<verifier>&resource=https%3A%2F%2Fmcp.executor.sh%2Fmcp
```

Expect `access_token`, `token_type: "Bearer"`, `expires_in`, `refresh_token`, `scope`. Refresh with
`grant_type=refresh_token&refresh_token=…&client_id=…`. A `401` means the grant was revoked or
expired: sign in again. A `403` means the owner lost access to the organization.

`GET https://mcp.executor.sh/mcp/whoami` with the bearer token returns the grant's organization,
scope and approval mode (`{"organization": {"id", "slug", "name"}, "mode"}`); Orbit shows it in Settings
and builds the personal-token MCP URL from the slug. Executor's `search` with `{namespace: "t3-code"}` (and
`{namespace: "opencode", query: "session"}`) lists the linked accounts (`namespaces[].accounts`,
`"service: acc_… (label) | acc_… (label)"`); Orbit takes the first unless the owner picks another.

## 2. Limit the phone to Orbit and T3 Code

Not used any more: syncing and publishing Orbit apps needs `tools.executor.*`. Kept for reference.

Scoped connections do this. A scoped connection is a named policy (apps, tools, events, accounts);
its MCP URL is `https://mcp.executor.sh/mcp?connection=<id>`. OAuth grants issued through it only
see and call the connection's tools, and policy edits apply to existing grants. Personal access
tokens are refused at connection URLs, so scoping requires OAuth.

**Needs human**: Executor offers no MCP tool to create connections. In the dashboard, open
**Connections** → **New connection**, name it "Orbit iPhone", turn on **Orbit** (All tools) and
**T3 Code** (All tools, or Specific tools: `t3_thread_launch`, `t3_thread_send`, `t3_thread_read`,
`t3_thread_list`, `t3_thread_interrupt`, `t3_project_list`, `t3_project_create`, `t3_project_update`), clear **Events**, and save. Then sign in as in 1 and pick it under **Access**.
Orbit can post to the connection's URL (`…/mcp?connection=<id>`, shown under **Copy MCP URL**)
or to the plain `/mcp`; the grant decides what is reachable.

## 3. Call tools over Streamable HTTP

The MCP endpoint speaks the 2025-06-18 Streamable HTTP transport: every message is a `POST` of one
JSON-RPC message with `Authorization: Bearer <access token>`,
`Accept: application/json, text/event-stream` and `Content-Type: application/json`. The reply is
either JSON or an SSE stream whose `data:` lines carry the JSON-RPC response; handle both. Keep
the `Mcp-Session-Id` response header from `initialize` and send it, plus
`MCP-Protocol-Version: 2025-06-18`, on later requests. A `404` for a session means start again with
`initialize`.

```json
{ "jsonrpc": "2.0", "id": 1, "method": "initialize",
  "params": { "protocolVersion": "2025-06-18", "capabilities": {},
              "clientInfo": { "name": "Orbit", "version": "1.0" } } }
```

then the notification `{ "jsonrpc": "2.0", "method": "notifications/initialized" }`.

The endpoint lists six fixed tools (`skills`, `search`, `describe`, `call`, `execute`, `resume`),
not one MCP tool per app tool. Call app tools through `call`:

```json
{ "jsonrpc": "2.0", "id": 2, "method": "tools/call",
  "params": { "name": "call",
              "arguments": { "calls": { "path": "tools.executor.appManagement.list",
                                        "input": { "path": { "organization": "hrudek" } } } } } }
```

The result (the JSON in the MCP result's content) wraps the tool's value:

```json
{ "status": "completed",
  "execution": { "ok": true,
    "value": { "path": "tools.executor.appManagement.list", "ok": true,
      "value": [ { "id": "app_fec556c2-…", "slug": "orbit-wasser", "name": "Orbit · Wasser", "activeVersion": "…" } ] } } }
```

Read `execution.value.ok`; on `false` the call failed and `execution.value.error.response` has
`code`, `status`, `message` and sometimes `reason` (for example `AppNameTaken`, or `SourceError` with reason
`conflict`).

`calls` also takes an array of `{ path, input }`; the results keep its order.

### Sync loop

1. `tools.executor.appManagement.list` with `{ path: { organization } }`. Orbit apps are those whose slug starts
   with `orbit-`; the Orbit id is the UUID part of the app id.
2. For each one whose `activeVersion` differs from the installed deployment:
   `tools.executor.apps.source` with `{ path: { organization, app } }` returns the deployed files, the deployment
   `id` and `sourceCommit`. Check and assemble the package (`orbit.json`, `ui/index.html`, `ui/public/`) and
   install it; an invalid package is skipped and the last working version stays.
3. An installed app missing from the list is removed. Reload widgets if anything changed.

Run it on launch, on foreground and after publishing.

### Publishing and history

- **New app:** `tools.executor.appManagement.create` with `{ path: { organization }, body: { name: "Orbit · <Name>", files } }`
  (a taken name fails with `AppNameTaken`; Orbit adds ` 2`, ` 3`), then `tools.executor.appManagement.deploy`
  with `{ path: { organization, app }, body: { files } }`.
- **Edit:** `tools.executor.appManagement.source` (`revision.commit`), then `tools.executor.appManagement.commit`
  with `{ body: { expected, files, message } }` (a stale `expected` fails with `SourceError` conflict), then
  `deploy` with `{ body: { commit } }`.
- **History:** `tools.executor.apps.versions`; a version's files from `apps.source` with `query.version`;
  `tools.executor.apps.activate` with `{ body: { version, expectedVersion } }` rolls back (fails with
  `AppVersionChanged` if the active version moved).
- **Delete:** `tools.executor.apps.remove` removes the app for good.

### REST alternative (personal access token)

With a personal access token there is also a plain REST route, no MCP session needed (from the
OpenAPI document, not run here because no token exists yet):

```http
POST https://api.executor.sh/api/organizations/6a61000f-c2eb-4847-a334-5797c6a906c1/apps/app_f9bf8f54-459c-42c0-8bfb-5014618b0f41/tools/call
Authorization: Bearer <personal access token>
Content-Type: application/json

{ "tool": "validate", "input": { "files": [ { "path": "orbit.json", "content": "…" } ] } }
```

`tool` is the path inside the app. Errors are JSON with `code`, `message` and, for tool failures,
`reference`. PAT on MCP: `https://mcp.executor.sh/org/<organization slug>/mcp` with the same bearer header; Orbit reads the slug from `whoami`.

**Needs human** for this path: **Account settings → Tokens → Create token**, scope "hrudek",
an expiry, then enter it in Orbit, which keeps it in the Keychain.

## 4. Approvals

The grant's approval mode decides what happens when a tool asks for approval:

| Mode (consent label) | Behavior for Orbit |
|---|---|
| `automatic` (**Automatic**, the default) | No pause; Executor accepts approval requests. Simplest for the phone. |
| `model` (**Through your agent**) | The call returns a pause; Orbit shows its own confirmation and calls `resume`. |
| `browser` (**In your browser**) | The pause has an `approvalUrl` the owner opens signed in to Executor; then `resume({ requestId })`. |
| `native` (**In your client**) | Needs MCP form elicitation over the open request; avoid on iOS. |

The orbit tools declare no approval, so they never pause. Choose **Automatic**, or **Through your
agent** if Orbit should confirm T3 Code launches itself. A paused call returns

```json
{ "status": "approval-required", "requestId": "<id>", "elicitation": { "message": "…", "requestedSchema": {} } }
```

and continues with the `resume` tool:
`{ "requestId": "<id>", "response": { "action": "accept", "content": {} } }` (or `"decline"`,
`"cancel"`). A pause expires after 15 minutes; never repeat the original call to continue it.

## 5. Hand complex app builds to a coding agent

Orbit's build queue classifies each app build (`Orbit/AI/BuildRouter.swift`). Simple apps and dashboards
are generated on the phone. Complex ones go to the coding agent chosen in Settings › Executor: games,
several screens, external APIs, larger record keeping, very long requests, edits of apps an agent built
(or with server tools or own files), and requests the in-app model hands over with
`{"handOff": {"reason"}}`. "ohne T3 Code" / "selbst bauen" keeps a build on the phone. Nothing else
starts an agent; Orbit itself is developed in T3 Code directly, not from the phone.

The prompt has the request, for edits the app's slug, and the full build UUID the agent writes to
`orbit.json` `package.build`. It tells the agent to read the `orbit-app` skill and the app's current
Executor source first, and to deploy the app as an Executor app.

**T3 Code** (`tools["t3-code"].*`, input `{ accountId, input }`):

1. **Launch:** `t3_thread_launch` with `{ title, message, clientRequestId, scratch: true }`: a thread
   without a project. `clientRequestId` is the build's launch id, so a launch whose answer got lost is sent again
   without a second thread.
2. **Poll:** every 15 s, `t3_thread_read` (`{ threadId, limit: 1 }`) for the status, then a sync. Every call
   after the launch, the cleanup too, uses the account the thread was launched with.
3. **Stop:** "Build in Orbit instead" and cancel call `t3_thread_interrupt` (`{ threadId, stop: true }`).
4. **Clean up:** when the build ends (published, failed, timed out, cancelled or switched),
   `t3_thread_organize` with `{ threadId, action: "archive" }`. T3 Code offers no thread delete. The cleanup
   (interrupt if the build was stopped, then archive) is saved to app defaults (`AgentCleanups`) before the
   build's state changes, and retried after sign-in and whenever Orbit becomes active. It stays until both
   steps went through or the thread is gone (`thread_not_found`; **verified** 2026-12-15). A refused interrupt
   counts as done only when `t3_thread_read` then shows the thread no longer running; entries never expire.
5. **Test connection:** `t3_thread_list` with `{ limit: 1, allProjects: true }` (outside a thread it needs a
   project or `allProjects`; **verified** 2026-12-15).

**OpenCode** (`tools.opencode.*`, input `{ accountId, input: { path?, body? } }`). OpenCode has no MCP
server; add its server to Executor from its OpenAPI document with the slug `opencode`. OpenCode 2.5.1
serves it at `/openapi.json` behind the server password (basic auth, user `opencode`); `/doc` is the web
UI (**verified** 2026-12-15). Orbit finds the session tools by operation name, 2.x first, then 1.x:
`session.create`; `session.prompt_async` or `session.prompt`; `session.active` or `session.status`;
`session.remove` or `session.delete`; `session.interrupt` or `session.abort`. The path parameter is
`sessionID` (`id` in older servers). 2.x answers are wrapped in `{ data }`.

1. **Launch:** session create with `{ body: { id, title } }` (`{ data: { id } }`), then the prompt
   `{ path: { sessionID }, body: { id, text } }`. Both ids come from the build's launch id, which the build
   record holds before the first call: `ses_<uuid hex>` and `msg_<uuid hex>`. A manual retry gets a new
   launch id (T3 Code's `clientRequestId` is the same launch id). OpenCode 2.5.1 answers a
   repeated create or prompt with the same session or message (**verified** 2026-12-15), so a replay after
   a lost answer or a restart duplicates nothing. 1.x servers pick their own ids and take
   `{ parts: [{ type: "text", text }] }`. A session cannot be project-less: it runs in the server's
   working directory.
2. **Poll:** `session.active` lists working sessions (`{ data: { [sessionID]: { type: "running" } } }`;
   1.x `session.status` with `busy` / `retry`); a session that is not listed is idle.
3. **Stop:** session interrupt. **Clean up:** session remove when the build ends, saved and retried as for
   T3 Code; a missing session (`SessionNotFoundError`) counts as gone.
4. **Test connection:** `session.active`.

The build is done when a package carrying the build UUID arrives; it fails when the agent reports a
failure, or stops eight checks in a row without the app, or after four hours.
