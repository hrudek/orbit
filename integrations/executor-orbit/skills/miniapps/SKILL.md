---
name: miniapps
description: Publish a mini-app to the owner's Orbit iPhone app. The manifest format (formatVersion 1), its components, data keys and templates, a checked example, and how to validate, store, update and delete one with the orbit tools.
---

# Publish an Orbit mini-app

Orbit is the owner's iPhone app. A mini-app is a JSON manifest, not code: Orbit draws it with one
renderer in the app and in the generic "Mini-App" home and lock screen widget. A manifest stored
here reaches the phone on its next sync, without an app release.

## Tools

| Tool | Use |
|---|---|
| `tools.orbit.miniapps.validate({ manifest })` | Check a manifest; returns `{ valid, issues: [{ path, message }] }`. Stores nothing. |
| `tools.orbit.miniapps.put({ manifest, source, baseRevision })` | Create or replace by `manifest.id`. Fails with every problem listed when invalid. With `baseRevision` (the `revision` you read, 0 for a new id) it fails with `MINIAPP_CONFLICT` if the mini-app changed since. |
| `tools.orbit.miniapps.list({})` | Stored mini-apps: `id`, `name`, `version`, `revision`, `updatedAt`, `source`. |
| `tools.orbit.miniapps.get({ id })` | One mini-app with its manifest. |
| `tools.orbit.miniapps.delete({ id })` | Remove it; the phone drops it on its next sync. |
| `tools.orbit.miniapps.changes({ sinceRevision })` | What changed after a revision; the phone's sync call. |

Workflow: `validate`, fix every issue, then `put` with `source` naming yourself, such as
`"t3-code thread <id>"` or `"claude"`. To change a mini-app, `get` it, edit it, raise `version` by
one and `put` it again with `baseRevision` set to the `revision` from `get`, so a change made on the
phone meanwhile is not overwritten; on `MINIAPP_CONFLICT`, `get` it again and merge. `steps` (Schritte) is built into Orbit and cannot be replaced or deleted.

## Manifest

All fields except `summary` are required:

- `formatVersion`: `1`.
- `id`: `^[a-z0-9][a-z0-9-]{0,63}$`, such as `hallo-orbit`. It names the mini-app; `put` with the same id replaces it.
- `name`: shown in the list, the title bar and the widget picker.
- `symbol`: an SF Symbol name, such as `figure.walk`, `sparkles`, `cup.and.saucer`.
- `tint`: a [color](#colors).
- `version`: integer ≥ 1; raise it on every change.
- `summary`: optional, one line.
- `dataBindings`: every data key the layouts read, except `date.now`. `[]` when none.
- `layout`: the full-screen component.
- `widgets`: `{}` or components for `systemSmall`, `systemMedium`, `systemLarge`,
  `accessoryCircular`, `accessoryRectangular`, `accessoryInline`. Large falls back to medium,
  medium to small; lock screen families have no fallback. `accessoryInline` shows one line: the
  first symbol and the text of all `text` and `number` components.

No other fields are allowed, in the manifest or in a component.

## Components

Every component has `type`, and may set `padding` (points), `color` and `expand` (`true` fills
the space).

| `type` | Fields (required in bold) |
|---|---|
| `vstack`, `hstack`, `zstack` | **`children`**, `spacing`, `alignment` |
| `text` | **`text`** (a template), `style`, `weight`, `alignment`, `lineLimit` |
| `number` | **`value`** (operand), `format`, `style`, `weight` |
| `ring` | **`value`**, **`goal`** (operands), `lineWidth`, `size` |
| `progress` | **`value`**, **`goal`** |
| `gauge` | **`value`**, **`goal`**, `text`, `symbol`: the lock screen gauge |
| `symbol` | **`name`**, `style`, `size` |
| `spacer` | `minLength` |
| `divider` | – |

- Operand: a number is a constant; a string is a numeric data key, such as `"health.steps.today"`.
- `style`: `largeTitle`, `title`, `title2`, `title3`, `headline`, `subheadline`, `body`, `callout`, `footnote`, `caption`, `caption2`.
- `weight`: `regular`, `medium`, `semibold`, `bold`, `heavy`, `black`.
- `alignment`: `leading`, `center`, `trailing`, `top`, `bottom`, `topLeading`, `topTrailing`, `bottomLeading`, `bottomTrailing`.

### Colors

`tint`, `primary`, `secondary`, `tertiary`, `red`, `orange`, `yellow`, `green`, `mint`, `teal`,
`cyan`, `blue`, `indigo`, `purple`, `pink`, `brown`, `gray`, `white`, `black`, or `#RRGGBB`.

## Data keys and templates

| Key | Kind |
|---|---|
| `health.steps.today` | number: steps since midnight |
| `health.steps.goal` | number: daily goal (10 000) |
| `health.steps.progress` | number: today / goal, 0…1 |
| `health.steps.updated` | date: last step update |
| `date.now` | date: when the view is drawn |

These are the only keys. A mini-app cannot fetch other data yet; write static text for anything
else.

A template is literal text with `{key}` or `{key:format}` placeholders; `{{` and `}}` are literal
braces. Formats: `plain` (default), `number` (`6.843`), `decimal` (`4,2`), `percent` (for 0…1:
`68 %`), `time` (`14:05`), `date` (`12.12.2026`), `weekday` (`Samstag`). Numbers and dates follow
the phone's region settings; the examples are for a German region.

## Example

```json
{
  "formatVersion": 1,
  "id": "hallo-orbit",
  "name": "Hallo Orbit",
  "symbol": "sparkles",
  "tint": "indigo",
  "version": 1,
  "summary": "Kam über Executor aufs Telefon.",
  "dataBindings": ["health.steps.today"],
  "layout": {
    "type": "vstack", "spacing": 16, "padding": 24,
    "children": [
      { "type": "symbol", "name": "sparkles", "size": 48, "color": "tint" },
      { "type": "text", "text": "Hallo Orbit!", "style": "largeTitle", "weight": "bold" },
      { "type": "text", "text": "Heute ist {date.now:weekday}, {date.now:time} Uhr.", "style": "title3", "color": "secondary" },
      { "type": "text", "text": "{health.steps.today:number} Schritte bisher.", "style": "body" }
    ]
  },
  "widgets": {
    "systemSmall": {
      "type": "vstack", "alignment": "leading", "spacing": 4,
      "children": [
        { "type": "symbol", "name": "sparkles", "style": "title2", "color": "tint" },
        { "type": "spacer" },
        { "type": "text", "text": "Hallo Orbit", "style": "headline" },
        { "type": "text", "text": "{date.now:weekday}", "style": "caption", "color": "secondary" }
      ]
    },
    "accessoryInline": { "type": "text", "text": "Hallo Orbit · {date.now:time}" }
  }
}
```

A step ring for a small widget: `{ "type": "ring", "value": "health.steps.today", "goal":
"health.steps.goal", "lineWidth": 10 }` with both keys in `dataBindings`.

The full contract is `docs/miniapp.schema.json` and `docs/miniapp-format.md` in the
`hrudek/orbit` repository.
