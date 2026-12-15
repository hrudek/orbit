# Orbit apps as Executor apps

Implemented. This page keeps the design contracts that the code refers to; the user-facing description is in
[`../executor.md`](../executor.md) and the package format in the "Package" section of
[`../miniapp-format.md`](../miniapp-format.md#package).

Every Orbit mini-app is its own Executor app (own Git source, versions, optional server tools). The phone
downloads the deployed files and runs them locally, so apps work offline (except what they fetch themselves or
call in Executor) and use the iPhone's data (Health, Calendar, Reminders) through `window.orbit` and layouts.
Any agent builds an Orbit app with the normal Executor app workflow plus the `orbit-app` skill. Mini-apps of
builds before this model were wiped once (`Orbit/Executor/LegacyWipe.swift`); there is no migration.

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
orbit.json       { "package": { formatVersion: 1, build?: "<coding agent build UUID>", publishID?: "<uuid>" },
                   "manifest": <the manifest without `id` and `web.html`> }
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
- One immutable package file per deployment and content: `Application Support/OrbitApps/<orbitID>/<deploymentID>-<hash>.pkg`
  (manifest + map of validated public path → bytes + MIME). `current.json` in the same folder names the live one
  and is the source of truth. An install validates the files, writes the package (temp file, then rename),
  switches `current.json`, then writes the manifest to `MiniAppStore` (App Group, for widgets/watch) and drops
  packages no record names. A crash before the switch keeps the previous version live; after it, `reconcile()`
  rewrites the manifest from the package. Open views stay pinned to their deployment until reload.
- Failed download / invalid package / disk error keeps the last working version; transient errors retry next sync.

### Runtime
- The `orbit-app` scheme handler is bound to one app + deployment, requires the exact host, serves only the
  package's public map (GET, exact path), 404 otherwise. Only the initial document navigation is allowed on the
  scheme; subframes on the scheme are blocked.
- The render probe serves the same map and allows same-origin fetches.
- Bridge trust policy: pages may call any Executor tool EXCEPT `tools.executor.*`
  (management), in both `tools.executor.x` and `tools["executor"].x` forms; native code only. Destructive native
  actions keep their confirmation.

### Errors
- Structured Executor errors: `{ status, code, reason?, message }` from MCP envelopes (`AppNameTaken`, `SourceError`
  conflict/other, `AppVersionChanged`, approval pause, transient 5xx/network).

## Known gap

- A new app whose deploy never landed accepts another writer's later deployment as its own
  (`Orbit/Executor/OrbitPublisher.swift`, `deploy` after `deploySent` with `kind == .create`).
