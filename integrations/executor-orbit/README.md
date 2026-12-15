# Orbit Executor app

A private [Executor](https://executor.sh) app, slug `orbit`, that stores Orbit app manifests.
Any agent with the owner's Executor connection (Claude in Orbit, a T3 Code thread, Claude Code) can
publish an app with `tools.orbit.miniapps.put`; the phone pulls it with
`tools.orbit.miniapps.changes` and shows it without an app release.

| Tool | Kind | |
|---|---|---|
| `validate({ files })` | query | `{ valid, issues, designIssues, publicPaths }` for an Orbit app package (files `{ path, content }`), assembled with a placeholder id; stores nothing. |
| `miniapps.list({})` | query | `{ revision, miniapps: [{ id, name, version, revision, updatedAt, source }] }` |
| `miniapps.get({ id })` | query | One app with `manifest`. Unknown id fails. |
| `miniapps.validate({ manifest })` | query | `{ valid, issues: [{ path, message }] }`; stores nothing. |
| `miniapps.put({ manifest, source?, baseRevision? })` | mutation | Validates, then stores by `manifest.id` and bumps the revision. Invalid manifests fail with every issue. With `baseRevision` (the revision the caller last read, 0 for a new id) it fails with `MINIAPP_CONFLICT` when the stored revision differs; without it, it replaces unconditionally. An identical manifest returns `changed: false` without a new revision; a different `source` is saved, also without a new revision, since the phone does not use it. |
| `miniapps.delete({ id })` | mutation | Marks it deleted and bumps the revision; `deleted: false` when it was not stored. |
| `miniapps.changes({ sinceRevision })` | query | `{ revision, changes, hasMore }`: apps whose revision is newer, with manifest or `deleted: true`, up to about 4 MB per page. Call again with the returned `revision` while `hasMore`. |

Orbit ships no apps of its own: every id is free, including `steps` and `sleep`, which this
store holds as normal apps (`docs/examples/`).

The revision is one counter for the whole store. The phone keeps the last `revision` it saw and
calls `changes` with it; `sinceRevision: 0` returns every stored app and every deletion.

Agents learn to build Orbit apps from the packaged skill
[`skills/orbit-app/SKILL.md`](skills/orbit-app/SKILL.md), read with
`skills({ app: "orbit", name: "orbit-app" })`: an Orbit app is its own Executor app named
`Orbit · <Name>` with `orbit.json` and `ui/index.html` (the package section of `docs/miniapp-format.md`),
the format, the `window.orbit` bridge, design rules for the iPhone and the unfolded Duo, a test harness
with a mock bridge, deploying and reporting. `validate({ files })` checks such a package as the phone
assembles it, with the design lint ([`package.ts`](package.ts)). How the iOS app calls these tools is in
[IOS-CLIENT.md](IOS-CLIENT.md).

## Validation

[`validate.ts`](validate.ts) checks a manifest against `docs/miniapp.schema.json` with
`@cfworker/json-schema` (no `eval`, so it runs in Executor's Workers runtime), then adds the checks
`Shared/MiniApp/MiniAppValidator.swift` makes beyond the schema: every key a component reads is in
`dataBindings` (except `date.now`), operands read numeric keys, and templates parse. Each component
is checked against the schema entry for its `type`, so an error names the component's own field
(`layout.children[1].style: must be one of …`) instead of one failed `oneOf` for the whole layout.

The schema covers formatVersion 1 and 2. A `formatVersion` 2 manifest (a web app) is checked against it as is:
`web: { bridgeVersion: 1, html, actions?, baseStyle? }` is required, `layout` is optional, `widgets` stays
required. Without `web` and `layout` it is a widget-only item, which needs at least one widget family. `html` is at most 262144 UTF-8 bytes (counted in bytes), and needs an `<html>` or `<body>` tag outside comments. The page may load
scripts, styles and data over https (Orbit allows the network). `web.actions` may only name catalog `health.*`, `calendar.*` and
`reminders.*` actions. Every other manifest is checked against the version 1 part of the schema
(`versionOne`), so version 1 issues stay as before (`test/v1-issues.golden.json`); version 1 may not carry
`web`. The shared fixtures in `docs/fixtures/manifests` run in both test suites. The store keeps manifests
as is, so there is no migration. [`examples/web-hello.json`](examples/web-hello.json) is a minimal web app.

On the wire a 256 KB page grows with JSON escaping (measured in `test/validate.test.ts`): typical code about
1.2× in the manifest and 1.5× in an MCP `tools/call` result (escaped twice); worst case, all quotes, 2× and 4×.
So `miniapps.changes` pages by size, see [IOS-CLIENT.md](IOS-CLIENT.md).

The schema has one source, `docs/miniapp.schema.json`. [`schema.ts`](schema.ts) is generated from
it, and the data keys, formats and component types the validator uses are read from it. The data
keys in the schema and the "Data keys" section of the skill come from `docs/data-bindings.json`:

```sh
node scripts/generate-bindings.mjs                                 # after changing docs/data-bindings.json
node integrations/executor-orbit/scripts/sync-schema.mjs          # after changing the schema
node integrations/executor-orbit/scripts/sync-schema.mjs --check  # run by .github/orbit/checks.sh
```

Then deploy the app again so the server accepts what the phone accepts.

## Develop

```sh
cd integrations/executor-orbit
npm install --no-package-lock
npm run check   # schema in sync, type check, node tests
```

## Deploy

The app is "Orbit" (slug `orbit`, id `app_f9bf8f54-459c-42c0-8bfb-5014618b0f41`) in the owner's
organization. It is private (only the owner can call it) and not published to Explore. Data lives in the app's own SQLite database
([`migrations/`](migrations)), kept across deploys.

`scripts/deploy-files.mjs` prints the deployable files (no tests, scripts or dev dependencies) as
`[{ path, content }]`. Commit and deploy them through the Executor MCP `execute` tool:

```js
const path = { organization: "<context.get organization>", app: "<app id>" };
const source = await tools.executor.appManagement.source({ path });
const saved = await tools.executor.appManagement.commit({
  path,
  body: { expected: source.revision.commit, files: FILES, message: "Update orbit" },
});
return await tools.executor.appManagement.deploy({ path, body: { commit: saved.revision.commit } });
```

With the `executor` CLI (`npm i -g executor@beta`, `executor login`), copy those files into a
directory and use `executor apps commit` and `executor apps deploy` instead.
