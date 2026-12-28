# Machines in the Library

The Library, Orbit's first tab, shows the user's machines when the connected [Executor](executor.md) has an app with the slug `orbit-fleet`. Without
an Executor connection it offers to connect. Without that app, or while it answers `{ "available": false }`, it says "No machines yet"
and offers to check again.

Orbit only reads: it calls the tool `current` (`tools.orbit-fleet.current`) with an empty input when the Library opens, on
return to the foreground, on pull to refresh and every minute while the Library or Search is visible; a chat or another sheet over it
stops it. The tool must need no approval. The last
report is kept on the phone, so the Library shows at once and offline. Signing in or out of Executor discards it. How the app gets its data is up to you, for example a
collector on one of the machines that checks the others and stores the result in the Executor app.

## What `current` returns

```json
{
  "available": true,
  "checked": "2026-12-27T21:30:00Z",
  "machines": [{
    "id": "studio-laptop",
    "name": "studio-laptop",
    "kind": "laptop",
    "model": "Fieldbook 14",
    "os": "Debian 13",
    "picture": "fieldbook-14-0123456789ab",
    "online": true,
    "lastSeen": "2026-12-27T21:30:00Z",
    "tailscale": { "state": "on", "version": "1.106.4", "updateAvailable": false },
    "ssh": "on",
    "login": { "host": "studio-laptop.example.ts.net", "port": 22, "user": "sam" },
    "t3": { "state": "running", "version": "0.1.16" },
    "metrics": { "cpu": 0.14, "memory": 0.61, "disk": 0.72, "uptimeSeconds": 262920,
                 "temperatureC": 48, "battery": 0.83, "charging": true },
    "services": [{ "name": "Docker", "state": "on", "detail": "12 containers" }],
    "issues": [{ "level": "warning", "text": "Disk 91% full" }]
  }]
}
```

| Field | |
|---|---|
| `checked` | Required. When the machines were checked. A report older than 10 minutes, or one that Orbit could not reload, is shown as not current, with this time and the last known problems. |
| `id` | Required, unique. |
| `kind` | `laptop`, `desktop`, `mini`, `pi`, `cloud`, `gateway`, `server`, `phone` or `foldable`; it picks the picture. Any other value, and `foldable` in versions before it, shows a server. |
| `picture` | The id of a photo of the machine, see below: up to 80 lowercase letters, digits and hyphens. |
| `online`, `lastSeen` | Without `online` the state is unknown. |
| `tailscale.state`, `ssh`, `services[].state` | `on`, `off` or `unknown`. |
| `login` | How to reach the machine over SSH. Each field is optional, and so is the object. It only fills in the first set-up of a [terminal](terminal.md); without it Orbit suggests `name` and port 22. Phones have no terminal. Never put a password or key here. |
| `t3.state` | [T3 Code](https://github.com/pingdotgg/t3code): `running`, `installed` (not running), `missing` or `unknown`. |
| `metrics` | Fractions from 0 to 1, seconds and °C. Every field is optional. |
| `issues[].level` | `warning` or `critical`. The tile shows the most serious issue up to its first colon and how many more there are (`5 failed units · +1`). An offline machine's tile says only that it is offline. The details list all issues in full. |

Report `unknown` for what could not be checked, never `off` or `missing`. Everything else is optional: a missing field has no
row in the details. Machines that need attention come first: critical issues, then offline machines, then
warnings. The rest follow, phones last; equal ones keep the order of the report. A phone, also a `foldable`, is usually asleep, so an offline
one needs no attention. Orbit ignores unknown fields.

## Photos

Orbit draws a picture of each `kind`. To show a photo instead, give the machine a `picture` id and add a tool `picture` (`tools.orbit-fleet.picture`)
that takes `{ "id": "…" }`, needs no approval and returns `{ "available": true, "id": "…", "data": "<base64>" }`, or `{ "available": false }`.
Orbit loads each id once and keeps it with the report for offline use, so a changed photo needs a new id; a hash of the file in the id does that. Use WebP, HEIC
or PNG with a transparent background on a canvas of 900 × 660 pixels, the device about 30 pixels above the lower edge. Until a photo is loaded, the machine
shows the picture of its `kind`.

The code is in `Orbit/Fleet/` (logic, unit-tested), `Orbit/Design/FleetViews.swift` and `Orbit/Design/DevicePicture.swift`. `scripts/devices/render.py` models and
renders the device pictures.
