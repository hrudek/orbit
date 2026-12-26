# Executor

Orbit connects to [Executor](https://executor.sh) under **Settings › Executor** (`orbit://executor`).
Every Orbit app is its own Executor app (`Orbit · <Name>`, slug `orbit-…`); Executor's `orbit` app checks their
packages with `orbit.validate`, and a coding agent app (`t3-code` or `opencode`) builds complex apps.
The client contract (endpoints, ids, responses) is `integrations/executor-orbit/IOS-CLIENT.md`.
The code lives in `Orbit/Executor/` (logic, unit-tested) and `Orbit/ExecutorScreens.swift` (views).

## Sign-in

- **OAuth 2.1 with PKCE and dynamic client registration** (recommended). Orbit reads the authorization
  server metadata, registers itself once per install as the public native client "Orbit iOS"
  (redirect `dev.rudek.orbit:/oauth/executor`), and opens the consent page in
  `ASWebAuthenticationSession`. On the consent page, allow every app: chat and web apps
  (`orbit.executor.*`) reach all of the owner's Executor apps. A scoped connection limits them to its apps. Access tokens are refreshed before
  they expire and after a 401. "Disconnect" revokes the refresh token.
- **Personal access token** (fallback). Orbit reads its organization from `/mcp/whoami`; it then goes to
  `https://mcp.executor.sh/org/<organization>/mcp` and carries all of the owner's permissions; it cannot be scoped.

Client id, tokens and the personal token are kept only in the app's Keychain (this device only,
after first unlock, never synced, not shared with the widgets), like the AI keys.

## MCP

`MCPSession` speaks Streamable HTTP (protocol 2025-06-18): `initialize`, then
`notifications/initialized`, then the `Mcp-Session-Id` and `MCP-Protocol-Version` headers on every request.
Replies can be JSON or SSE. A 404 starts a new session, and a 401 refreshes the token once.
App tools are reached through Executor's `call` tool. A paused call (`approval-required`) shows an
alert ("Allow", "Approve in browser", "Decline"). With browser approval, Orbit opens the page and
resumes only after the owner taps "Approved, continue". Orbit continues with `resume` and never
repeats the original call. If the refresh token is rejected (`invalid_grant`), Executor shows
"Not connected – sign in again".

## Queries

`ExecutorQueryFetcher` fetches the apps' `"source": "executor"` queries when they are due: when Orbit opens, while it is
open, and in a background task. Widgets read the stored results.

A refreshing tap on a Home Screen widget of an app with such queries runs `RefreshQueriesIntent`. Its
`allowedExecutionTargets` is `.main`, so iOS runs it in Orbit's process, in the background, where the sign-in is
and only one process ever refreshes the tokens. The intent:

1. flips the `tapToggle` flag, if the app has one, and reloads the widgets;
2. fetches all executor queries of that app, due or not, with 8 seconds per query. A token refresh is
   never cut off, because that could lose the new refresh token, so a fetch that needs one can take longer. Taps during the fetch flip the flag and join it;
3. returns after the fetch, or after 3 seconds at the latest. iOS always reloads the widget then; a slower fetch goes on
   in background time and reloads the widgets when it is done.

A failed fetch keeps the last values, sets `error` and does not postpone the next regular fetch. Widgets of apps
without executor queries refresh in the extension and never start Orbit.

## Apps in Executor

An Orbit app is an Executor app named `Orbit · <Name>` whose slug starts with `orbit-` and whose source has
`orbit.json` (package metadata and the manifest) and, for a web app, `ui/index.html` plus optional `ui/public/`
files. Its Orbit id is the UUID part of the Executor app id. The format is the "Package" section of
[`miniapp-format.md`](miniapp-format.md); the `orbit-app` skill of Executor's `orbit` app tells agents how to build one.

## Sync

Orbit syncs on launch and on foreground (at most once a minute), on pull-to-refresh, with "Sync now", and
after publishing. A sync calls `appManagement.list`, and for every `orbit-` app whose active version differs
from the installed deployment it downloads the deployed files with `apps.source` and installs them
(`Application Support/OrbitApps/`). The manifest goes to the App Group for widgets and the watch. An app removed in
Executor is removed on the phone. An invalid package is skipped and logged and the last working version stays;
a failed download is retried next sync. Installed apps run offline.

## Publishing

Apps made or changed by Orbit's AI are published as Executor apps: a new app with `appManagement.create`, then
`appManagement.deploy`; an edit reads `appManagement.source`, then `appManagement.commit` on top of the active
deployment's commit and `appManagement.deploy`. Each step is recorded, so a publish interrupted by a relaunch
resumes. If the app changed elsewhere or the phone is offline, the change stays a draft under "Not saved yet".
Apps with their own server tools or other `ui/public/` files go to the coding agent instead.
Deleting an app asks first, then removes the Executor app for good (`apps.remove`) and the app on the phone.

## History

An app's versions come from `apps.versions`; a version's files from `apps.source` with that version.
"Use version from …" calls `apps.activate` with the expected active version; the newer versions stay.

## Coding agents

Orbit builds simple apps itself. The router (`Orbit/AI/BuildRouter.swift`) sends complex ones, and edits of apps
an agent built, to the coding agent picked under "Complex apps go to": T3 Code or OpenCode, each reached through
its Executor app. Each agent has a section with its status, account and "Test connection" (one cheap read).
A T3 Code build is a thread without a project (`scratch: true`) and is archived when the build ends; an OpenCode
build is a session in the OpenCode server's folder and is deleted when the build ends. The agent deploys the app
as an Executor app; the build id in `orbit.json` marks the build done when the next sync brings it. Details: `integrations/executor-orbit/IOS-CLIENT.md` § 4.
