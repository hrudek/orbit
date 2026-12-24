# Executor

Orbit connects to [Executor](https://executor.sh) under **Settings › Executor** (`orbit://executor`).
Every synced app is its own Executor app (`Orbit · <Name>`, slug `orbit-…`); Executor's `orbit` app checks their
packages with `orbit.validate`, and a coding agent app (`t3-code` or `opencode`) builds the ideas you send it.
Apps added from a JSON file (`local-<uuid>`) live only on the phone; sync never touches or uploads them.
The client contract (endpoints, ids, responses) is `integrations/executor-orbit/IOS-CLIENT.md`.
The code lives in `Orbit/Executor/` (logic, unit-tested) and `Orbit/ExecutorScreens.swift` (views).

## Sign-in

- **OAuth 2.1 with PKCE and dynamic client registration** (recommended). Orbit reads the authorization
  server metadata, registers itself once per install as the public native client "Orbit iOS"
  (redirect `dev.rudek.orbit:/oauth/executor`), and opens the consent page in
  `ASWebAuthenticationSession`. On the consent page, allow every app: web apps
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
alert ("Allow", "Approve in Browser", "Decline"). With browser approval, Orbit opens the page and
resumes only after the owner taps "Continue". Orbit continues with `resume` and never
repeats the original call. If the refresh token is rejected (`invalid_grant`), Executor shows
"Not connected – sign in again".

## Apps in Executor

An Orbit app is an Executor app named `Orbit · <Name>` whose slug starts with `orbit-` and whose source has
`orbit.json` (package metadata and the manifest) and, for a web app, `ui/index.html` plus optional `ui/public/`
files. Its Orbit id is the UUID part of the Executor app id. The format is the "Package" section of
[`miniapp-format.md`](miniapp-format.md); the `orbit-app` skill of Executor's `orbit` app tells agents how to build one.

## Sync

Orbit syncs on launch and on foreground (at most once a minute), on pull-to-refresh, with "Sync Now", and
after publishing. A sync calls `appManagement.list`, and for every `orbit-` app whose active version differs
from the installed deployment it downloads the deployed files with `apps.source` and installs them
(`Application Support/OrbitApps/`). The manifest goes to the App Group for widgets and the watch. An app removed in
Executor is removed on the phone. An invalid package is skipped and logged and the last working version stays;
a failed download is retried next sync. Installed apps run offline.

## Publishing

Orbit publishes apps built in Orbit, and JSON files you choose to publish, as Executor apps: a new app with
`appManagement.create`, then `appManagement.deploy`; an edit reads `appManagement.source`, then `appManagement.commit` on top of the active
deployment's commit and `appManagement.deploy`. Each step is recorded, so a publish interrupted by a relaunch
resumes. If the app changed elsewhere or the phone is offline, the change stays a draft under "Not saved yet".
Orbit can't change apps with their own server tools or other `ui/public/` files; send those changes to the
coding agent.
Deleting an app asks first, then removes the Executor app for good (`apps.remove`) and the app on the phone.

## History

An app's versions come from `apps.versions`; a version's files from `apps.source` with that version.
"Use Version from …" calls `apps.activate` with the expected active version; the newer versions stay.

## Coding agents

A build goes to an agent only when you send it: Add › Describe an Idea (or App Info › Change App) offers
"Send to …" for the agent picked under Settings › Executor › Coding agent, T3 Code or OpenCode, each reached
through its Executor app. A failed launch stays failed until you retry it; Orbit never builds the app itself
instead. "Copy Brief" needs no connection: any tool that can reach your Executor can deploy the app, and the next
sync brings it.
Each agent has a section with its status, account and "Test connection" (one cheap read).
A T3 Code build is a thread without a project (`scratch: true`) and is archived when the build ends; an OpenCode
build is a session in the OpenCode server's folder and is deleted when the build ends. The agent deploys the app
as an Executor app; the build id in `orbit.json` marks the build done when the next sync brings it. Details: `integrations/executor-orbit/IOS-CLIENT.md` § 4.
