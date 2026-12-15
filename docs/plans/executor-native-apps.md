# Plan: Orbit apps as Executor apps

Status: done (U1–U7 merged).

## Goal

Every Orbit mini-app is its own Executor app (own Git repo, versions, optional server tools). The phone downloads
the deployed files and runs them locally, so apps work offline (except what they fetch themselves or call in
Executor) and use the local iOS integration (HealthKit, Calendar, Reminders via `window.orbit` and layouts). Any
agent, anywhere (Orbit's in-app AI, T3 Code, Claude Code, ChatGPT with Executor), builds an Orbit app with the
normal Executor app workflow plus one Orbit skill that also makes it fit the iPhone and the unfolded iPhone Duo.

No migration, no backward compatibility. Existing mini-apps (phone files, `miniapps` table) are wiped.

## Verified (spike 2026-12-15, hosted Executor, org `hrudek`, spike apps removed afterwards)

1. An app with a plain `ui/index.html` (inline `<script>`, CDN `<script src>`, `<script src="/app.js">`) and plain
   files in `ui/public/` deploys without React: CLI 11–14 s, MCP `appManagement.deploy` 4–6 s.
2. `apps.source` (deployed source, optional `query.version`) returns every file, `ui/public/` and a 300 KB JS file
   included, as text, ~0.5 s. The response carries `id` (deployment) and `sourceCommit`.
3. `appManagement.list` returns every app with `id` (`app_<uuid>`, immutable), `slug`, `name`, `activeVersion`.
4. Lifecycle over MCP works: `appManagement.create` → `deploy {files}`; `appManagement.source` (`revision.commit`)
   → `commit {expected}` (stale → 409 `SourceError` reason conflict) → `deploy {commit}`; `apps.versions`;
   `apps.activate {version, expectedVersion}`; `apps.remove`; own tools callable as `tools["<slug>"].<tool>`.
5. Name `Orbit · Spike Zwei` → slug `orbit-spike-zwei`. An existing name fails with `AppNameTaken`.
6. Orbit's Executor sign-in has full access (owner statement), so the phone may call `tools.executor.*`.

## Contracts

### Identity
- Orbit id = the UUID part of the Executor app id (`app_fec556c2-…` → `fec556c2-…`): immutable across renames,
  valid for `MiniAppValidator.isValidID`, never reused after delete/recreate. Local install metadata keeps
  `{ organization, executorAppID, slug, deploymentID, sourceCommit }`; tool calls use the slug.
- Browser storage (WebAppDocument base URL) and action grants stay keyed by the Orbit id.
- An account/organization switch wipes the installed apps.

### Package (an "Orbit app")
An Executor app whose slug starts with `orbit-` and whose source contains `orbit.json`:
```
index.ts         defineApp({}, …): no tools, or the app's own server tools (online only)
package.json     { name, private, type: "module", dependencies: { apps: <framework.release> } }
orbit.json       { "package": { formatVersion: 1, build?: "<full T3 build UUID>", publishID?: "<uuid>" },
                   "manifest": <manifest exactly as today minus `id` and minus `web.html`> }
ui/index.html    the page, present iff manifest.web exists; ≤ 262144 bytes
ui/public/**     optional public text files (JS, CSS, JSON, SVG, …)
```
- Assembly (shared fixtures in Swift and TypeScript): manifest + `id` + `web.html` = `ui/index.html` → existing
  schema and validators unchanged (incl. `state`, `layout`, `widgets`). `package` metadata is stripped first.
- Rejected: missing `orbit.json`, `id` or `web.html` inside the manifest, `ui/index.html` without `web` or the
  reverse, object/binary entries, more than 200 files or 4 MB of public files, invalid paths.
- Paths: ASCII only, `/`-separated segments matching `[A-Za-z0-9._-]+`, no leading `/`, no `.`/`..` segments,
  no duplicates when compared ASCII-lowercased, only under `ui/public/` for served files. Checked before anything is written.
- Offline rule: boot-critical JS/CSS must be inline or in `ui/public/`. The phone vendors `https` `<script src>`
  and `<link rel=stylesheet href>` of an in-app-AI page into `ui/public/vendor/` at publish time.

### Installation on the phone
- One immutable package file per deployment: `Application Support/OrbitApps/<orbitID>/<deploymentID>.pkg`
  (manifest + map of validated public path → bytes + MIME). Staged, validated, then the manifest is written to
  `MiniAppStore` (App Group, for widgets/watch) and the install record is switched; crash-safe; the previous
  package is kept until the new one is live. Open views stay pinned to their deployment until reload.
- Failed download / invalid package / disk error keeps the last working version; transient errors retry next sync.

### Runtime
- The `orbit-app` scheme handler is bound to one app + deployment, requires the exact host, serves only the
  package's public map (GET, exact path), 404 otherwise. Only the initial document navigation is allowed on the
  scheme; subframes on the scheme are blocked.
- The render probe serves the same map and allows same-origin fetches.
- Bridge trust policy (YOLO stays, per owner): pages may call any Executor tool EXCEPT `tools.executor.*`
  (management), in both `tools.executor.x` and `tools["executor"].x` forms; native code only. Destructive native
  actions keep their confirmation.

### Errors
- Structured Executor errors: `{ status, code, reason?, message }` from MCP envelopes (`AppNameTaken`, `SourceError`
  conflict/other, `AppVersionChanged`, approval pause, transient 5xx/network) instead of `toolFailed(String)`.

## Units

Order: U1 ∥ U2 → U3 ∥ U4 → U5 → U6 → U7. Each PR keeps `orbit-checks.yml` green (checks.sh, npm, Swift Linux
tests). Simulator after merge. Reviews: GPT-6.3 Astra.

### U1 Package format, `orbit-app` skill, validator (`integrations/executor-orbit`, `docs/`, `scripts/`)
- Package section in `docs/miniapp-format.md`; `docs/orbit-package.schema.json`; fixtures in
  `docs/fixtures/packages/` (valid web, layout, widget-only, public assets; invalid cases above).
- One skill `orbit-app` replacing `miniapps` + `agent-webapp`: trigger description ("build an app, dashboard or
  widget for Orbit or my iPhone"), package layout, naming `Orbit · <Name>`, create/deploy with CLI or
  `tools.executor.appManagement.*` (read current Git source before editing), offline rule, `window.orbit`,
  iPhone (393 px) AND unfolded iPhone Duo (≈1000×700 / 700×1000, right system column) rules, test harness serving
  `ui/public` under the same absolute paths, Duo sizes, validation, reporting.
- Update every consumer of the old skills: `scripts/generate-bindings.mjs` markers, `RenderProbeTests`,
  `WebRuntimeTests`, `validate.test.ts`, `package.json` scripts, `deploy-files.mjs`.
- `orbit` Executor app: add `validate({ files })` (assembles with a placeholder id, runs existing checks + design
  lint). Old `miniapps.*` tools and table stay until U7. Deploy.
- Acceptance: checks green; fixtures pass/fail identically in TS; skill names iPhone + Duo rules.

### U2 Phone foundations, no behavior change (`Orbit/Executor`, `Shared/MiniApp`)
- Structured Executor errors (MCPClient, ExecutorAuth) with realistic envelope tests.
- `ExecutorAppsClient`: list, framework, create, source (working + deployed, version), commit, deploy, versions,
  activate, remove; typed results.
- `OrbitPackage`: path validation, assembly (files → manifest + public map), split (manifest → files), Orbit id
  from Executor id, vendoring planner (find external script/style URLs, rewrite). Swift tests use the U1 fixtures
  (U2 may add its own copies; U1's fixture set wins on merge).
- Acceptance: Linux tests for all of the above.

### U3 Installer + runtime (`Orbit/WebRuntime`, `Orbit/WebApp`, `Shared/MiniApp`)
- Package store with staging, atomic switch, keep-last-working, pinned views; scheme handler per contract;
  probe serving; bridge policy blocking `tools.executor.*`.
- Acceptance: tests for traversal, cross-app/host requests, server-source access (`index.ts` not served),
  interrupted install, update while open, both tool-path forms blocked.

### U4 HealthKit in the web bridge (`Orbit/WebRuntime/WebBridge.swift`, generator prompt, `docs/orbit.d.ts`)
- Read-only Health data via the existing native providers (same keys as `docs/data-bindings.json`): request
  permission, read, refresh; mock in the harness; prompt + skill updated. Health writes stay native actions.
- Acceptance: tests replacing the "Health unavailable" expectation; offline read works (local HealthKit).

### U5 Read path cutover: sync, wipe, delete (`Orbit/Executor`, `OrbitModel`, Settings, ExecutorScreens)
- New sync: list → `orbit-` slugs with changed `activeVersion` → `apps.source {version}` → install (U3).
  Removed in Executor → removed locally. Invalid → skipped, logged, last working kept.
- Idempotent wipe before model init: old mini-apps, MiniAppHistory, ExecutorSyncState, DeletedMiniApps, pending
  builds, mini-app pins (keep shortcut pins), browser storage, grants; no bundled Agenda sample.
- Delete = confirmed permanent `apps.remove` (online only); chat/Settings "restore" flows removed.
- Remove old syncer, conflicts UI, LegacyBuiltins' sync dependency, local-only publish controls.
- Acceptance: tests for diffing (new/changed/unchanged/removed/invalid/transient), wipe idempotence, widget picker
  without `steps` default, watch payload of a synced layout app, deep link by Orbit id.

### U6 Write path cutover: publishing, history, T3 (`Orbit/AI`, `BuildQueue`, `T3AppBuilds`, `T3Tasks`)
- Async publish returning the installed manifest or a durable draft. Persisted operation: package files,
  `publishID`, chosen name, base (working commit + active deployment), assigned Executor id, completed stage.
  Resume without regenerating; an ambiguous create is reconciled by finding the app whose `orbit.json` carries
  the `publishID`. New name collision → ` 2`, ` 3`.
- Edit: base = active deployment's `sourceCommit`; if the working commit differs (unpublished changes, rollback) or
  commit returns conflict, keep the draft and tell the user ("App wurde woanders geändert"); no blind retry.
  The in-app AI edits only `orbit.json` manifest + `ui/index.html` and keeps all other files; it merges back
  fields the generator drops (widgets, layout, state, watch). Packages with server tools or other `ui/public`
  files than `vendor/` route edits to T3 Code.
- History = `apps.versions` + `apps.source {version}` + `apps.activate {expectedVersion}`; offline says so.
- T3: full build UUID in `orbit.json` `package.build`; prompt: read `orbit-app` skill, read current Executor Git
  source first, deploy with the CLI, fall back to MCP management tools when the CLI is not signed in; completion
  = a synced package carrying the build id.
- Acceptance: tests for create, collision, lost create response, termination after create/commit/deploy,
  offline draft, conflict paths, edit keeps foreign files and widgets, rollback, T3 marker.

### U7 Cleanup + docs
- Drop `miniapps.*` tools, table (migration), revision code from the `orbit` Executor app; redeploy.
- Remove dead Swift code/tests (the old `miniapps` tool paths), update README, `docs/executor.md`,
  `integrations/executor-orbit/README.md`, `IOS-CLIENT.md`. Delete this plan's "status" line → done.

## Done means

- An app built by Orbit's AI appears in Executor as `Orbit · <Name>` and on the phone; edits create new versions;
  history rolls back; delete removes the Executor app.
- An app built by another agent following `orbit-app` appears on the phone after the next sync, fitting iPhone and
  unfolded Duo.
- In airplane mode, synced apps open and run incl. vendored libraries and Health/Calendar/Reminders data; only
  network fetches and Executor calls fail.
- Widgets/watch/deep links work for synced apps. Linux checks green after every merge; simulator after U6/U7.

## Follow-ups
- A new app whose deploy never landed accepts another writer's later deployment as its own
  (`Orbit/Executor/OrbitPublisher.swift` ~342, `deploy` after `deploySent` with `kind == .create`).
- A failed Health query inside a query group keeps the whole group's cached values
  (`Orbit/Health/HealthReader.swift` ~393/431/446).
- The iPhone smoke test is still open.

## Assumptions
- Polling sync as today (launch, foreground, pull-to-refresh). App data stays on the device unless an app uses its
  own server tools. Pages may call any non-management Executor tool (owner's YOLO policy).
- Between the U5 and U6 merges, the app cannot publish new apps (short, testing phase).
