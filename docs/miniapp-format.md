# Mini-app format (formatVersion 1)

A mini-app is a JSON manifest, not compiled code. Orbit stores manifests in the App Group
(`group.dev.rudek.orbit`, folder `MiniApps/<id>.json`) and draws them with one SwiftUI renderer in
the app and in the generic "Mini-App" widget. New manifests appear in the app and in the widget
picker without an app update.

The JSON Schema in [`miniapp.schema.json`](miniapp.schema.json) is the strict contract; emit
manifests that validate against it. The `orbit` Executor app validates published manifests with a
generated copy: after changing the schema, run `node integrations/executor-orbit/scripts/sync-schema.mjs`
and redeploy it ([README](../integrations/executor-orbit/README.md)).

The app decodes leniently so one mistake does not hide a whole mini-app: unknown fields and
unreadable optional values (an unknown `weight`, `style`, `color`, …) are ignored, and a component
with an unknown `type` or missing required fields draws nothing. A manifest is skipped (and logged)
only when it is not JSON, has a newer `formatVersion`, or lacks `id`, `name`, `symbol`, `version`
or `layout`. `MiniAppValidator` reports what the schema rejects on the decoded manifest: ids,
names, data keys and their kinds, templates, number ranges, unknown and invalid components. Option
values the decoder ignored are only caught by the schema.

## Manifest

| Field | Type | |
|---|---|---|
| `formatVersion` | `1` | Format of this document. A newer value is rejected. |
| `id` | string | `^[a-z0-9][a-z0-9-]{0,63}$`, unique; names the file. |
| `name` | string | Shown in the list, the title bar and the widget picker. |
| `symbol` | string | SF Symbol name, e.g. `figure.walk`. |
| `tint` | color | Accent color, see [Colors](#colors). |
| `version` | integer ≥ 1 | Content version. A bundled mini-app replaces a stored one only when its version is higher. |
| `summary` | string | Optional, one line under the name. |
| `dataBindings` | data keys | Every key the layouts read (see [Data keys](#data-keys)). |
| `layout` | component | The full-screen mini-app. |
| `widgets` | object | One optional component per family: `systemSmall`, `systemMedium`, `systemLarge`, `accessoryCircular`, `accessoryRectangular`, `accessoryInline`. |

A widget family without a layout falls back to the next smaller home screen layout (large → medium →
small); lock screen families have no fallback. `accessoryInline` shows one line: the first symbol and
the text of all `text` and `number` components.

## Components

Every component is an object with a `type`. All components also take `padding` (points),
`color` (foreground color for it and its children) and `expand` (`true` fills the available space).

| `type` | Fields | Notes |
|---|---|---|
| `vstack`, `hstack`, `zstack` | `children` (required), `spacing`, `alignment` | `alignment`: `leading`, `center`, `trailing`, `top`, `bottom`, `topLeading`, `topTrailing`, `bottomLeading`, `bottomTrailing`. |
| `text` | `text` (required), `style`, `weight`, `alignment`, `lineLimit` | `text` is a [template](#templates). |
| `number` | `value` (required), `format`, `style`, `weight` | One large value, rounded monospaced digits. Default format `number`, style `title`. |
| `ring` | `value`, `goal` (required), `lineWidth`, `size` | Circular progress `value / goal`. Without `size` it fills its space. |
| `progress` | `value`, `goal` (required) | Linear progress bar. |
| `gauge` | `value`, `goal` (required), `text`, `symbol` | The system lock screen gauge; center shows `symbol` and/or `text`. |
| `symbol` | `name` (required), `style`, `size` | SF Symbol; `size` in points overrides `style`. |
| `spacer` | `minLength` | Flexible space. |
| `divider` | – | A thin line. |

`value` and `goal` are *operands*: a JSON number is a constant, a string is a numeric data key
(`"value": "health.steps.today"`, `"goal": 10000`).

`style`: `largeTitle`, `title`, `title2`, `title3`, `headline`, `subheadline`, `body`, `callout`,
`footnote`, `caption`, `caption2`. `weight`: `regular`, `medium`, `semibold`, `bold`, `heavy`, `black`.

Rings and progress bars draw in the component's `color`, else the tint.

## Templates

Text is literal except for placeholders: `{key}` or `{key:format}` inserts a data value, `{{` and
`}}` are literal braces. A missing value shows as `–`.

`Heute {health.steps.today:number} von {health.steps.goal:number} Schritten`

Numbers and dates follow the device's region settings; the examples are for a German region.

| Format | Value | Example (de-DE) |
|---|---|---|
| `plain` (default) | number or date | `6843`, `12.12.2026, 14:05` |
| `number` | number | `6.843` |
| `decimal` | number | `4,2` |
| `percent` | fraction 0…1 | `68 %` |
| `time` | date | `14:05` |
| `date` | date | `12.12.2026` |
| `weekday` | date | `Samstag` |

## Data keys

| Key | Kind | |
|---|---|---|
| `health.steps.today` | number | Steps since midnight (HealthKit, CoreMotion while the app is open; widgets read HealthKit directly once the app has asked for access). Reads 0 after midnight until new data arrives. |
| `health.steps.goal` | number | Daily step goal (10 000). |
| `health.steps.progress` | number | `today / goal`, for `percent`. Reads 0 after midnight until new data arrives. |
| `health.steps.updated` | date | When the step count was last updated. |
| `date.now` | date | The time the view is drawn (the widget entry's date). |

Providers write their latest values with a timestamp and an optional expiry to `snapshot.json` in
the App Group. The app reloads widgets when a value changed and 15 minutes passed, the step goal was
reached, or the app goes to the background.

## KI-Erstellung

Orbit can create and change mini-apps from a description ("Neue Mini-App", "Mit KI ändern …"), using
Anthropic (Messages API, the schema as the input schema of a `save_miniapp` tool) or DeepSeek (chat
completions in JSON mode). The system prompt is this document and the JSON Schema, bundled with the
app, plus the data key catalog. The app decodes the reply leniently, runs `MiniAppValidator` and
sends the problems back for up to two repair rounds; it also asks for at least a `systemSmall`
widget layout. The host sets `id` and `version`: a change keeps the id and counts the version up, a
new mini-app never replaces another. Nothing is saved until the preview is confirmed. API keys stay
in the app's Keychain (this device only, not synced, not shared with extensions).

## Example

The built-in "Schritte" mini-app: [`Orbit/MiniApps/steps.miniapp.json`](../Orbit/MiniApps/steps.miniapp.json).
A minimal one:

```json
{
  "formatVersion": 1,
  "id": "hello",
  "name": "Hallo",
  "symbol": "hand.wave",
  "tint": "orange",
  "version": 1,
  "dataBindings": ["date.now"],
  "layout": { "type": "text", "text": "Hallo, heute ist {date.now:weekday}.", "style": "title" },
  "widgets": {
    "systemSmall": { "type": "text", "text": "{date.now:weekday}", "style": "headline" }
  }
}
```
