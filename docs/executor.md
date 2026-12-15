# Executor

Orbit connects to [Executor](https://executor.sh) under **Einrichtung › Executor** (`orbit://executor`).
Executor's `orbit` app stores the app manifests; its `t3-code` app starts T3 Code threads.
The client contract (endpoints, ids, responses) is `integrations/executor-orbit/IOS-CLIENT.md`.
The code lives in `Orbit/Executor/` (logic, unit-tested) and `Orbit/ExecutorScreens.swift` (views).

## Sign-in

- **OAuth 2.1 with PKCE and dynamic client registration** (recommended). Orbit reads the authorization
  server metadata, registers itself once per install as the public native client "Orbit iOS"
  (redirect `dev.rudek.orbit:/oauth/executor`), and opens the consent page in
  `ASWebAuthenticationSession`. On the consent page, allow every app: chat and web apps
  (`orbit.executor.*`) reach all of the owner's Executor apps. A scoped connection limits them to its apps. Access tokens are refreshed before
  they expire and after a 401. "Trennen" revokes the refresh token.
- **Personal access token** (fallback). Orbit reads its organization from `/mcp/whoami`; it then goes to
  `https://mcp.executor.sh/org/<organization>/mcp` and carries all of the owner's permissions; it cannot be scoped.

Client id, tokens and the personal token are kept only in the app's Keychain (this device only,
after first unlock, never synced, not shared with the widgets), like the AI keys.

## MCP

`MCPSession` speaks Streamable HTTP (protocol 2025-06-18): `initialize`, then
`notifications/initialized`, then the `Mcp-Session-Id` and `MCP-Protocol-Version` headers on every request.
Replies can be JSON or SSE. A 404 starts a new session, and a 401 refreshes the token once.
App tools are reached through Executor's `call` tool. A paused call (`approval-required`) shows an
alert ("Erlauben", "Im Browser freigeben", "Ablehnen"). With browser approval, Orbit opens the page and
resumes only after the owner taps „Freigegeben, fortsetzen“. Orbit continues with `resume` and never
repeats the original call. If the refresh token is rejected (`invalid_grant`), Executor shows
„Nicht verbunden – erneut anmelden“.

## App sync

Orbit syncs on launch and on foreground (at most once a minute), on pull-to-refresh, on
„Jetzt synchronisieren“, and after an app is saved or deleted on the phone. Each sync first pulls
`orbit.miniapps.changes` since the last revision (page after page while `hasMore`, at most 20 per sync), then, with „In Executor speichern“ on (the default),
pushes the phone's changes. A save writes its file at once; its sync state, deletes and syncs go through
one queue, and a push skips an app whose save is not recorded yet, so they never overwrite each
other's files or state. A deletion Orbit pushed keeps its revision, so its echo in the next pull is
ignored. When a sync wrote or
deleted apps, Orbit reloads them even if the push afterwards failed.

For each app that came from or went to Executor, `executor-sync.json` in the App Group container
stores the revision and a fingerprint of the version both sides last agreed on. A deletion on the phone
leaves a tombstone until Executor has deleted the app too. Pulling then works like this:

- A changed manifest is validated again (`MiniAppValidator`) and written. Widget timelines are reloaded.
- An app that only exists on the phone is never touched. If Executor has a different app with
  the same id, that becomes a conflict.
- If an app was changed or deleted on the phone since the last sync, a remote change or deletion
  does not replace it. It becomes a conflict („Konflikt · lokal behalten“). Under Executor › Konflikte, or in
  the app's menu, „Executor-Version übernehmen“ takes Executor's version; „Lokal behalten“ publishes
  the phone's version (or deletion) on the next push.
- A change that cannot be written (a file error) is not marked as synced. The cursor stays before it, so the
  next sync retries it.
- A manifest this build cannot read (a newer `formatVersion` or validator rule) is skipped and remembered in
  `unreadable`; the cursor moves on. The first sync of a newer build reads those apps again with
  `orbit.miniapps.get`.

Pushing calls `orbit.miniapps.put` (source „Orbit iOS“) for apps whose fingerprint changed, and
`orbit.miniapps.delete` for tombstones. Each put sends `baseRevision`, the revision both sides last
agreed on (0 for a new app). If Executor has a newer version, it rejects the put with
`MINIAPP_CONFLICT`; Orbit then pulls again in the same sync, and the change becomes a conflict instead of
replacing that version. If that pull does not bring the newer version, Orbit reads it with
`orbit.miniapps.get`. Each app is pushed on its own: a failed push is listed under the sync status
and retried on the next sync without holding back the others. A synced
app shows „Über Executor · <source>“.

A save also knows the version the edit started from. If a sync replaced that version with Executor's
while the change sheet was open, the sheet warns, and saving records a conflict instead of overwriting
Executor's version unseen. An app saved again under the id of one deleted on the phone, before that
deletion reached Executor, is published as a new version instead of being deleted.

## T3 Code tasks

"An T3 Code senden" is available in the "Neue App" and change sheets and in an app's menu.
It calls `t3-code.t3_thread_launch` with the T3 Code account and Orbit project found after sign-in (by
repository, else the title "Orbit", else "No project"), in a worktree from `origin/main`.
The prompt tells the agent to publish an app through the `orbit` app (no release needed) or, if
native code is needed, to open a PR in hrudek/orbit. Launched threads are listed under "Aufgaben",
and `t3_thread_read` updates their status. Apps the agent publishes arrive with the next sync.
