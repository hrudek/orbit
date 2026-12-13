# Curated app links for Verknüpfungen

`docs/app-links.json` lists how to open other apps from Orbit: URL schemes, universal-link domains, useful deep links and a Shortcuts fallback. It is **reference data for the in-app AI and agents**, not app configuration: nothing in it is pre-installed as a dock item. When the owner says "leg mir T3 Code ins Dock", the AI looks the app up here and proposes a Verknüpfung.

The format is checked against `docs/app-links.schema.json` (JSON Schema 2020-12) by `.github/orbit/check_app_links.py`, which `.github/orbit/checks.sh` runs in the Linux CI job.

## How agents should use it

1. Find the entry by `id`, `name` or `bundleId`. If there is none, say so; do not guess a scheme.
2. Pick the link in this order:
   1. a `deepLinks` URL that does what the owner asked (fill `{placeholders}` and URL-encode the values);
   2. an `https://` universal link from `universalLinkDomains`, when the app should open at a web-equivalent page;
   3. the first entry of `schemes` as a plain launcher (`name://`);
   4. `shortcutsFallback`: a shortcut that does 'Open App', started with `shortcuts://run-shortcut?name=<name>`;
   5. `webUrl` as the last resort.
3. `unverifiedSchemes` are community-reported. Offer them only with a warning, or prefer another route.
4. `confidence` is per entry: `high` = official docs or the app's own files; `medium` = confirmed in part (for example AASA yes, scheme only from community lists); `low` = unverified or known to be fragile. Say it when you propose a `low` entry.
5. Never put a secret, token or personal ID in a template. Values like pairing payloads come from the owning app.

## Fields

| Field | Meaning |
| --- | --- |
| `id`, `name`, `category` | Stable slug, display name, group |
| `hasIosApp`, `bundleId` | Whether an iOS app exists; its bundle id (`null` if none or unknown) |
| `schemes[]` | Schemes documented by the vendor or read from the app's Info.plist (no `:` or `//`) |
| `unverifiedSchemes[]` | Community-reported schemes only |
| `universalLinkDomains[]` | Hosts that were checked, or are known, to open the app |
| `deepLinks[]` | `{purpose, url, params?}`; `{x}` in `url` is a value to fill in |
| `shortcutsFallback` | Hint for apps without (or with fragile) schemes |
| `confidence`, `sources[]`, `verifiedAt` | How sure, where from, when |
| `notes`, `webUrl`, `appStoreUrl` | Optional context |

## Assessment: is a curated list a good idea?

Yes, as hints, no as a source of truth.

- **Stability.** Documented schemes (Claude Code routes, Things, Todoist, Obsidian, Home Assistant, Google Maps, Slack, Shortcuts) are stable. Many others are community knowledge and can change with any app update; Apple's own `prefs:` / `App-Prefs:` panes broke repeatedly (iOS 18 removed most sub-paths). Universal-link domains are the most stable: the AASA file is public and versioned with the app.
- **No declaration needed to open.** `UIApplication.open(_:)` on any scheme works without `LSApplicationQueriesSchemes`. Only `canOpenURL` needs the scheme listed in the Info.plist, and iOS caps that list at about 50 schemes per app; beyond that `canOpenURL` returns false. Orbit should therefore just try `open` and handle failure ("App nicht installiert"), not probe with `canOpenURL`.
- **`prefs:` / `App-Prefs:`.** Private and undocumented; only `app-settings:` (own app's settings) is supported. Treat all pane links as best effort and `low` confidence. App Store review has rejected apps using them, which matters only if Orbit ever ships there.
- **Universal links from inside an app.** iOS opens an installed app for an `https` link only when the link comes from a user tap in another app or from `UIApplication.open`; a link typed into Safari's address bar, a same-domain navigation in Safari, or a `no_universal_links` marker (ChatGPT, Claude honour one) stays in the browser. An app can also bounce back to Safari for paths it cannot show (seen with ChatGPT `/plugins`).
- **Shortcuts fallback.** Apps without a scheme (Camera, Weather, Tailscale) are reachable through a shortcut with 'Open App', started by `shortcuts://run-shortcut?name=…`. This briefly switches to Shortcuts and needs the owner to create the shortcut once, so it is a fallback, not the default.
- **Risk.** A wrong entry opens nothing or the wrong app. Mitigations: `confidence`, `unverifiedSchemes`, `verifiedAt`, and the rule that agents never invent schemes.

Key findings (checked 2026-12-13):

- **ChatGPT** (`com.openai.chat`): universal links confirmed on `chatgpt.com` and `chat.openai.com` (`/c/*`, `/g/*`, `/voice`; the bare `/` only with `?q=`, `?prompt=` or `#native`; `openai.com` lists no components). No official custom scheme; `chatgpt://` is community-only.
- **Claude** (`com.anthropic.claude`): `claude://code`, `claude://code/new?q=…&repo=…` officially documented for iOS (Code routes only); `https://claude.ai/new`, `/chat/<uuid>`, `/project/<uuid>` are universal links.
- **T3 Code** (`com.t3tools.t3code`): has an iOS app (a remote client for your own T3 Code servers). Scheme `t3code`, universal links `https://app.t3.codes/threads/*`. Not the same as T3 Chat (`t3.chat`).
- **OpenCode** (`ai.opencode.mobilecode`): has an iOS app (companion for OpenCode on your computer). Schemes `opencode` and `opencode-ios` (from the Info.plist in the public opencode-mobile repo); universal link `opencode.ai/pair` for pairing only. Web: <https://opencode.ai>.
- **Executor**: no iOS app found; use <https://executor.sh>.

## Adding or changing an entry

1. Find the bundle id: `curl -s "https://itunes.apple.com/lookup?id=<appStoreId>" | jq '.results[0].bundleId'`.
2. Find schemes: vendor docs first; else the app's `Info.plist` (`CFBundleURLSchemes`), from an open-source repo or a decrypted IPA you own. Put a scheme in `schemes` only when it comes from one of those; anything else goes in `unverifiedSchemes`.
3. Check universal links: `curl -sL https://<domain>/.well-known/apple-app-site-association` and read `applinks` (`appID(s)` must end in the bundle id; `components`/`paths` show which URLs open the app, `exclude: true` entries are ignored).
4. Test on a device when possible (`xcrun simctl openurl booted '<url>'` works on a simulator with the app installed).
5. Add the entry to `docs/app-links.json` (keep `apps` ordered by area), set `confidence`, put every source in `sources`, set `verifiedAt`. Run `python3 .github/orbit/check_app_links.py`.

The checker enforces the schema, unique ids, and that every deep link uses a scheme listed in `schemes`/`unverifiedSchemes` or a host from `universalLinkDomains`/`webUrl`.

## Verification method used for the first version

- AASA files fetched with `curl` for all relevant domains (results are in `sources`; a 404 or HTML answer means "not confirmed").
- Bundle ids from the iTunes lookup/search API.
- Official docs where they exist (Claude help center, Todoist, Things, Home Assistant, Obsidian, Google Maps, Slack, Telegram, WhatsApp, Spotify, Apple's URL scheme reference).
- T3 Code's `apps/mobile/app.config.ts` and OpenCode's mobile Info.plist for schemes.
- Not tested on a device: all entries are `verifiedAt` the date above by documents and files only. Entries marked `low` need a device test before an agent relies on them.
