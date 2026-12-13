# Executor

Orbit connects to [Executor](https://executor.sh) under **Einrichtung › Executor** (`orbit://executor`).
Executor's `orbit` app stores the mini-app manifests; its `t3-code` app starts T3 Code threads.
The client contract (endpoints, ids, responses) is `integrations/executor-orbit/IOS-CLIENT.md`.
The code lives in `Orbit/Executor/` (logic, unit-tested) and `Orbit/ExecutorScreens.swift` (views).

## Sign-in

- **OAuth 2.1 with PKCE and dynamic client registration** (recommended). Orbit reads the authorization
  server metadata, registers itself once per install as the public native client "Orbit iOS"
  (redirect `dev.rudek.orbit:/oauth/executor`), and opens the consent page in
  `ASWebAuthenticationSession`. On the consent page, pick the scoped connection "Orbit iPhone"
  (apps Orbit and T3 Code), so the phone reaches nothing else. Access tokens are refreshed before
  they expire and after a 401. "Trennen" revokes the refresh token.
- **Personal access token** (fallback). It goes to `https://mcp.executor.sh/org/hrudek/mcp` and carries
  all of the owner's permissions; it cannot be scoped.

Client id, tokens and the personal token are kept only in the app's Keychain (this device only,
after first unlock, never synced, not shared with the widgets or the keyboard), like the AI keys.

## MCP

`MCPSession` speaks Streamable HTTP (protocol 2025-06-18): `initialize`, then
`notifications/initialized`, then the `Mcp-Session-Id` and `MCP-Protocol-Version` headers on every request.
Replies can be JSON or SSE. A 404 starts a new session, and a 401 refreshes the token once.
App tools are reached through Executor's `call` tool. A paused call (`approval-required`) shows an
alert ("Erlauben", "Im Browser freigeben", "Ablehnen"). With browser approval, Orbit opens the page and
resumes only after the owner taps „Freigegeben, fortsetzen“. Orbit continues with `resume` and never
repeats the original call. If the refresh token is rejected (`invalid_grant`), Executor shows
„Nicht verbunden – erneut anmelden“.

## Mini-app sync

Orbit syncs on launch and on foreground (at most once a minute), on pull-to-refresh, on
„Jetzt synchronisieren“, and after a mini-app is saved or deleted on the phone. Each sync first pulls
`orbit.miniapps.changes` since the last revision, then, with „In Executor speichern“ on (the default),
pushes the phone's changes. Syncs, saves and deletes run one at a time, so they never overwrite each
other's state.

For each mini-app that came from or went to Executor, `executor-sync.json` in the App Group container
stores the revision and a fingerprint of the version both sides last agreed on. A deletion on the phone
leaves a tombstone until Executor has deleted the app too. Pulling then works like this:

- A changed manifest is validated again (`MiniAppValidator`) and written. Widget timelines are reloaded.
- A built-in mini-app (`steps`) and a mini-app that only exists on the phone are never touched.
- If a mini-app was changed or deleted on the phone since the last sync, a remote change or deletion
  does not replace it. It becomes a conflict („Konflikt · lokal behalten“). Under Executor › Konflikte, or in
  the mini-app's menu, „Executor-Version übernehmen“ takes Executor's version; „Lokal behalten“ publishes
  the phone's version (or deletion) on the next push.
- A change that cannot be written (a file error) is not marked as synced. The cursor stays before it, so the
  next sync retries it.

Pushing calls `orbit.miniapps.put` (source „Orbit iOS“) for mini-apps whose fingerprint changed, and
`orbit.miniapps.delete` for tombstones. A push always follows a pull, so a newer version in Executor
turns into a conflict instead of being replaced. Built-in mini-apps stay local. A synced mini-app shows
„Über Executor · <source>“.

## T3 Code tasks

"An T3 Code senden" is available in the "Neue Mini-App" and change sheets and in a mini-app's menu.
It calls `t3-code.t3_thread_launch` in the T3 project "Orbit", in a worktree from `origin/main`.
The prompt tells the agent to publish a mini-app through the `orbit` app (no release needed) or, if
native code is needed, to open a PR in hrudek/orbit. Launched threads are listed under "Aufgaben",
and `t3_thread_read` updates their status. Mini-apps the agent publishes arrive with the next sync.
