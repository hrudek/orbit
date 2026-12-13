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
alert ("Erlauben", "Im Browser freigeben", "Ablehnen") and continues with `resume`. Orbit never repeats
the original call.

## Mini-app sync

On launch and on foreground (at most once a minute), from pull-to-refresh, and from
"Jetzt synchronisieren", Orbit calls `orbit.miniapps.changes` with the last revision, then:

- writes each changed manifest to the App Group after `MiniAppValidator` checks it, then reloads widget timelines;
- deletes a mini-app only if it came from Executor;
- never replaces a built-in mini-app (`steps`), a mini-app that exists only on this phone, or a newer local version.

The revision, and which mini-apps came from Executor (with their `source`), are stored in `executor-sync.json`
in the app's container. A synced mini-app shows "Über Executor · <source>".
With "In Executor speichern" on (the default), mini-apps created or changed on the phone go to
`orbit.miniapps.put` (source "Orbit iOS"), so every agent sees them. Built-in mini-apps stay local.

## T3 Code tasks

"An T3 Code senden" is available in the "Neue Mini-App" and change sheets and in a mini-app's menu.
It calls `t3-code.t3_thread_launch` in the T3 project "Orbit", in a worktree from `origin/main`.
The prompt tells the agent to publish a mini-app through the `orbit` app (no release needed) or, if
native code is needed, to open a PR in hrudek/orbit. Launched threads are listed under "Aufgaben",
and `t3_thread_read` updates their status. Mini-apps the agent publishes arrive with the next sync.
