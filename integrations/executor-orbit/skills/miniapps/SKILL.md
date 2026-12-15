---
name: miniapps
description: Publish an app to the owner's Orbit iPhone app. The manifest format (formatVersion 1, revision 1.2), its components, data keys (steps, sleep, workouts, Activity rings and every readable Health type) and templates, actions that write (Health, Calendar, Reminders, notifications, …) with interactive components and on-device state, checked examples, and how to validate, store, update and delete one with the orbit tools.
---

# Publish an Orbit app

Orbit is the owner's iPhone app. An app is a JSON manifest, not code: Orbit draws it with one
renderer in Orbit and in the generic "App" home and lock screen widget. A manifest stored
here reaches the phone on its next sync, without an app release.

## Tools

| Tool | Use |
|---|---|
| `tools.orbit.miniapps.validate({ manifest })` | Check a manifest; returns `{ valid, issues: [{ path, message }] }`. Stores nothing. |
| `tools.orbit.miniapps.put({ manifest, source, baseRevision })` | Create or replace by `manifest.id`. Fails with every problem listed when invalid. With `baseRevision` (the `revision` you read, 0 for a new id) it fails with `MINIAPP_CONFLICT` if the app changed since. |
| `tools.orbit.miniapps.list({})` | Stored apps: `id`, `name`, `version`, `revision`, `updatedAt`, `source`. |
| `tools.orbit.miniapps.get({ id })` | One app with its manifest. |
| `tools.orbit.miniapps.delete({ id })` | Remove it; the phone drops it on its next sync. |
| `tools.orbit.miniapps.changes({ sinceRevision })` | What changed after a revision; the phone's sync call. |

Workflow: `validate`, fix every issue, then `put` with `source` naming yourself, such as
`"t3-code thread <id>"` or `"claude"`. To change an app, `get` it, edit it, raise `version` by
one and `put` it again with `baseRevision` set to the `revision` from `get`, so a change made on the
phone meanwhile is not overwritten; on `MINIAPP_CONFLICT`, `get` it again and merge.

A coding agent building a bigger web app (several screens, logic, external APIs, games) also reads
`skills({ app: "orbit", name: "agent-webapp" })`: a test harness with a mock bridge, and how to report back.

## Manifest

All fields except `summary`, `state` and `web` are required. `layout` is required for `formatVersion` 1 and optional for 2, which requires `web` unless the item is widget-only (no `web`, no `layout`, at least one widget):

- `formatVersion`: `1` (declarative layout), or `2` for a web app (`web` required; not allowed in 1) or a widget-only item (neither `web` nor `layout`).
- `id`: `^[a-z0-9][a-z0-9-]{0,63}$`, such as `hallo-orbit`. It names the app; `put` with the same id replaces it.
- `name`: shown in the list, the title bar and the widget picker.
- `symbol`: an SF Symbol name, such as `figure.walk`, `sparkles`, `cup.and.saucer`.
- `tint`: a [color](#colors).
- `version`: integer ≥ 1; raise it on every change.
- `summary`: optional, one line.
- `dataBindings`: every data key the layouts read, except `date.now`. `[]` when none.
- `state`: optional, values the app keeps on the phone (see [State and actions](#state-and-actions)).
- `web`: `{ bridgeVersion: 1, html, actions?, baseStyle? }`, see [Web apps](#web-apps). Required for `formatVersion` 2.
- `layout`: the full-screen component. Optional for `formatVersion` 2.
- `widgets`: `{}` or components for `systemSmall`, `systemMedium`, `systemLarge`,
  `accessoryCircular`, `accessoryRectangular`, `accessoryInline`. Large falls back to medium,
  medium to small; lock screen families have no fallback. `accessoryInline` shows one line: the
  first symbol and the text of all `text` and `number` components.

No other fields are allowed, in the manifest or in a component.

## Web apps

Prefer a web app for an app's own screen: `formatVersion` 2 with `web.html`, one HTML document
with full HTML, CSS and JS that the iOS app shows in a web view. It may use the network over https. It
talks to the phone through the `window.orbit` bridge; the API is documented in
[`docs/orbit.d.ts`](https://github.com/hrudek/orbit/blob/main/docs/orbit.d.ts) in the Orbit repo.

- `web.bridgeVersion`: `1`, required; a newer one is rejected.
- `web.html`: hard limit 262144 UTF-8 bytes (256 KB); aim for about 64 KB. It must contain `<html` or `<body`.
- It may load libraries from a CDN (`<script src="https://cdn.jsdelivr.net/npm/chart.js">`) and `fetch` https APIs;
  use absolute https URLs (relative ones load nothing). Each app keeps its own `localStorage`.
- `web.actions`: reserved; bridge version 1 gives the page no way to run actions, so leave it out (only
  `health.*`, `calendar.*` and `reminders.*` actions from [Actions](#actions) would validate).
- `web.baseStyle`: optional, `false` drops Orbit's baseline stylesheet.
- `layout` is optional (the Watch uses it when present); `widgets` is still required (`{}` for none) and stays
  declarative. See `examples/web-hello.json`.

The page's data comes, in this order, from `orbit.data` (the iPhone's reminders and calendars),
`orbit.executor` (connected services; find tools with `search`, read their inputs with `describe`, never
guess either), `localStorage`/IndexedDB only for the app's own entries, and a public https API only for
what neither covers. Never invented, sample or hard-coded "real" data: a missing source gets a calm hint
in the page and a line in your report. Text is German; dates and numbers follow the device locale
(`toLocaleString(undefined, …)`, never a fixed `"de-DE"`).

Orbit loads native defaults for plain HTML and a component kit (lists, rows, switches, segmented controls,
search, stat tiles, badges, sheets, and `orbit-page`/`orbit-split`/`orbit-columns`/`orbit-grid` layouts that
use the width of the unfolded iPhone Duo; `<html>` gets `orbit-wide` and `--orbit-content-width`). Write
semantic HTML plus the kit, page CSS only for what it lacks, one column on the phone, and keep `body`'s
`--orbit-safe-*` padding (the floating bar and the Duo's system column). `validate` and `put` also return
`designIssues`: they never make a manifest invalid, but fix every `error` (text below 11 px) and avoid the
warnings. The `agent-webapp` skill has the full rules, layout examples and a test harness.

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

Interactive components (in `layout` only, never in `widgets`):

| `type` | Fields (required in bold) |
|---|---|
| `button` | **`title`** (template), **`actions`**, `symbol`, `style` (`prominent`, `bordered`, `plain`) |
| `quickLog` | **`title`**, **`label`** (e.g. `"+250 ml"`), **`actions`**, `subtitle`, `symbol` |
| `stepper` | **`title`**, `state` or `name` (exactly one), `step`, `min`, `max` |
| `toggle` | **`title`**, `state` or `name` (exactly one) |
| `field` | **`name`**, `label`, `placeholder`, `kind` (`text`, `number`) |
| `form` | **`children`**, **`submitTitle`**, **`actions`**, `symbol`, `spacing` |

### Colors

`tint`, `primary`, `secondary`, `tertiary`, `red`, `orange`, `yellow`, `green`, `mint`, `teal`,
`cyan`, `blue`, `indigo`, `purple`, `pink`, `brown`, `gray`, `white`, `black`, or `#RRGGBB`.

## Templates

A template is literal text with `{key}` or `{key:format}` placeholders; `{{` and `}}` are literal
braces. Formats: `plain` (default), `number` (`6.843`), `decimal` (`4,2`), `percent` (for 0…1:
`68 %`), `time` (`14:05`), `date` (`12.12.2026`), `weekday` (`Samstag`), `duration` (seconds:
`7 Std., 32 Min.`), `unit` (the key's display in the phone's units: `4,2 km`, `36,6 °C`). Numbers,
dates and units follow the phone's region settings; the examples are for a German region. Use
`unit` for every key with a unit; `number` shows the stored value (meters, kcal).

Write all text in German. When an app needs data no key below provides (calendar, weather,
location, …), it needs native code: say so, or with a T3 Code task open a pull request in
`hrudek/orbit` that adds the source to `docs/data-bindings.json` and its provider in the app.

## State and actions

`state` declares up to 20 values kept on the phone (not synced): `{"glasses": {"kind": "number",
"initial": 0, "min": 0, "max": 20, "daily": true}}`. Kinds: `number`, `text`, `flag` (reads 1/0),
`list` (reads one item per line, plus `state.<name>.count`). `daily` resets at midnight. Read them
as `state.<name>` in templates and operands; do not list them in `dataBindings`.

`actions` is a list of 1–5 invocations `{"action": "<id>", "params": {…}}`, run in order. A
parameter is a literal, `{"input": "<name>"}` (a `field`, `stepper` or `toggle` with that `name`) or
`{"data": "<key>"}` (a declared data key or `state.<name>`). The phone asks the owner once per
app and category before the first write, asks again before destructive actions, and checks
every range. Prefer a `quickLog` per common amount plus a `health.undoLast` button for logging apps.

## Actions

<!-- actions:begin -->
<!-- Generated from docs/actions.json by scripts/generate-bindings.mjs. Do not edit. -->
Parameters in bold are required. A component runs at most 5 actions; Orbit runs at most
30 actions a minute per app and 12 of the same action. Destructive actions always ask
for confirmation.

### Health

Needs the owner's grant for this app. Health: write access, asked per data type the first time an action saves it.

| Action | Parameters | |
|---|---|---|
| `health.logWater` | **`milliliters`**: number 1…5000. Amount in ml (up to 5 l). | Log water |
| `health.logCaffeine` | **`milligrams`**: number 1…1000. Amount in mg; an espresso has about 65. | Log caffeine |
| `health.logEnergy` | **`kilocalories`**: number 1…10000. Energy eaten, in kcal. | Log food energy |
| `health.logProtein` | **`grams`**: number 0.1…500. Grams. | Log protein |
| `health.logCarbohydrates` | **`grams`**: number 0.1…1000. Grams. | Log carbohydrates |
| `health.logFat` | **`grams`**: number 0.1…500. Grams. | Log fat |
| `health.logWeight` | **`kilograms`**: number 20…400. Body weight in kg. | Log weight |
| `health.logBodyMassIndex` | **`value`**: number 10…80. Body mass index. | Log BMI |
| `health.logBodyFat` | **`percent`**: number 2…75. Body fat in percent (2–75). | Log body fat |
| `health.logHeight` | **`centimeters`**: number 40…250. Height in cm. | Log height |
| `health.logHeartRate` | **`bpm`**: number 25…250. Beats per minute, measured by hand. | Log heart rate |
| `health.logBloodGlucose` | **`mgPerDeciliter`**: number 20…600. Blood glucose in mg/dl. | Log blood glucose |
| `health.logBloodPressure` | **`systolic`**: number 60…250. mmHg; must be higher than diastolic.<br>**`diastolic`**: number 30…150. mmHg. | Log blood pressure |
| `health.logMindfulMinutes` | **`minutes`**: number 1…180. A session of this length that ends now. | Log mindful minutes |
| `health.logMood` | **`valence`**: number -1…1. -1 very unpleasant … 0 neutral … 1 very pleasant.<br>`kind`: one of `momentaryEmotion`, `dailyMood`, default `"momentaryEmotion"`. An emotion right now or the mood of the day.<br>`label`: one of `amazed`, `amused`, `angry`, `annoyed`, `anxious`, `ashamed`, `brave`, `calm`, … (38). Optional, one feeling. | Log mood |
| `health.logSleep` | **`hours`**: number 0.25…16. Hours asleep.<br>`endedHoursAgo`: number 0…24, default `0`. When the sleep ended; 0 is now. | Log sleep |
| `health.logWorkout` | **`activity`**: one of `walking`, `running`, `cycling`, `swimming`, `hiking`, `yoga`, `pilates`, `dance`, … (16). The kind of workout.<br>**`minutes`**: number 1…600. Duration; the workout ends now.<br>`kilocalories`: number 1…5000. Optional active energy. | Log workout |
| `health.logMenstrualFlow` | **`flow`**: one of `unspecified`, `light`, `medium`, `heavy`, `none`. How heavy.<br>`cycleStart`: bool, default `false`. Whether this is the first day of a cycle. | Log menstrual flow |
| `health.logSymptom` | **`symptom`**: one of `abdominalCramps`, `acne`, `bladderIncontinence`, `bloating`, `breastPain`, `chestTightnessOrPain`, `chills`, `constipation`, … (36). A symptom type.<br>`severity`: one of `unspecified`, `notPresent`, `mild`, `moderate`, `severe`, default `"unspecified"`. How strong. | Log symptom |
| `health.undoLast` (destructive) | – | Deletes the newest Health sample this app saved. It never deletes other data. |

### Calendar

Needs the owner's grant for this app. Calendar: full access (EventKit).

| Action | Parameters | |
|---|---|---|
| `calendar.createEvent` | **`title`**: text ≤ 200. Event title.<br>`startsInMinutes`: number 0…525600, default `0`. Start, in minutes from now.<br>`durationMinutes`: number 1…10080, default `60`. Length in minutes.<br>`allDay`: bool, default `false`. An all-day event on the start's day.<br>`notes`: text ≤ 500. Optional notes. | Add event |
| `calendar.updateLastEvent` | `title`: text ≤ 200. New title.<br>`startsInMinutes`: number 0…525600. New start, in minutes from now.<br>`durationMinutes`: number 1…10080. New length in minutes. | Changes the newest event this app added. |
| `calendar.deleteLastEvent` (destructive) | – | Deletes the newest event this app added; never other events. |

### Reminders

Needs the owner's grant for this app. Reminders: full access (EventKit).

| Action | Parameters | |
|---|---|---|
| `reminders.create` | **`title`**: text ≤ 200. Reminder title.<br>`list`: text ≤ 100. List name; the default list when missing or not found.<br>`dueInMinutes`: number 0…525600. Optional due time, in minutes from now.<br>`notes`: text ≤ 500. Optional notes. | Add reminder |
| `reminders.setCompleted` | **`title`**: text ≤ 200. Title of the reminder (case-insensitive).<br>`list`: text ≤ 100. Optional list name.<br>`completed`: bool, default `true`. false marks it open again. | Complete reminder |
| `reminders.completeAll` (destructive) | **`list`**: text ≤ 100. List name. | Complete all in list |
| `reminders.deleteLast` (destructive) | – | Deletes the newest reminder this app added; never other reminders. |

### Contacts

Needs the owner's grant for this app. Contacts access.

| Action | Parameters | |
|---|---|---|
| `contacts.create` | **`givenName`**: text ≤ 100. First name.<br>`familyName`: text ≤ 100. Last name.<br>`phone`: text ≤ 40. Phone number.<br>`email`: text ≤ 200. Email address. | Add contact |

### Notifications

Needs the owner's grant for this app. Notifications (alerts and sounds).

| Action | Parameters | |
|---|---|---|
| `notifications.schedule` | **`name`**: text ≤ 40. Names it, so a later schedule replaces it and cancel finds it.<br>**`title`**: text ≤ 100. Notification title.<br>`body`: text ≤ 300. Optional text.<br>**`inMinutes`**: number 1…10080. Delay in minutes (up to 7 days). | Schedule notification |
| `notifications.cancel` | **`name`**: text ≤ 40. The name given to schedule. | Cancel notification |

### Shortcuts and links

Needs the owner's grant for this app. None from iOS; Orbit asks before an app opens other apps.

| Action | Parameters | |
|---|---|---|
| `system.openURL` | **`url`**: text ≤ 2000, a link. A link starting with https:, http:, mailto:, tel:, sms:, maps: or orbit:. Shortcuts go through system.runShortcut. | Open link |
| `system.runShortcut` | **`name`**: text ≤ 100. The shortcut's name.<br>`input`: text ≤ 500. Optional text passed as input. | Run shortcut |

### This app

Needs no grant. None: the app's own state, haptics and the clipboard.

| Action | Parameters | |
|---|---|---|
| `system.haptic` | `style`: one of `success`, `warning`, `error`, `light`, `medium`, `heavy`, `selection`, default `"success"`. Feedback style. | Haptic |
| `system.copy` | **`text`**: text ≤ 2000. Text to copy to the clipboard. | Copy |
| `state.increment` | **`state`**: state name (number). A number state.<br>`by`: number -100000…100000, default `1`. Amount; negative counts down. The result stays within the state's min and max. | Count up or down |
| `state.setNumber` | **`state`**: state name (number). A number state.<br>**`value`**: number -1000000…1000000. The new value, clamped to the state's min and max. | Set number |
| `state.setText` | **`state`**: state name (text). A text state.<br>**`text`**: text ≤ 500. The new text. | Set text |
| `state.toggle` | **`state`**: state name (flag). A flag state. | Toggle |
| `state.append` | **`state`**: state name (list). A list state.<br>**`text`**: text ≤ 500. The new last item. | Add to list |
| `state.removeLast` | **`state`**: state name (list). A list state. | Remove last item |
| `state.reset` (destructive) | **`state`**: state name (number, text, flag, list). Any state; it goes back to its initial value. | Reset |

Long value lists:

- `health.logMood` `label`: `amazed`, `amused`, `angry`, `annoyed`, `anxious`, `ashamed`, `brave`, `calm`, `confident`, `content`, `disappointed`, `discouraged`, `disgusted`, `drained`, `embarrassed`, `excited`, `frustrated`, `grateful`, `guilty`, `happy`, `hopeful`, `hopeless`, `indifferent`, `irritated`, `jealous`, `joyful`, `lonely`, `overwhelmed`, `passionate`, `peaceful`, `proud`, `relieved`, `sad`, `satisfied`, `scared`, `stressed`, `surprised`, `worried`
- `health.logWorkout` `activity`: `walking`, `running`, `cycling`, `swimming`, `hiking`, `yoga`, `pilates`, `dance`, `functionalStrengthTraining`, `traditionalStrengthTraining`, `highIntensityIntervalTraining`, `rowing`, `elliptical`, `stairClimbing`, `mindAndBody`, `other`
- `health.logSymptom` `symptom`: `abdominalCramps`, `acne`, `bladderIncontinence`, `bloating`, `breastPain`, `chestTightnessOrPain`, `chills`, `constipation`, `coughing`, `diarrhea`, `dizziness`, `drySkin`, `fainting`, `fatigue`, `fever`, `generalizedBodyAche`, `hairLoss`, `headache`, `heartburn`, `hotFlashes`, `lossOfSmell`, `lossOfTaste`, `lowerBackPain`, `memoryLapse`, `nausea`, `nightSweats`, `pelvicPain`, `rapidPoundingOrFlutteringHeartbeat`, `runnyNose`, `shortnessOfBreath`, `sinusCongestion`, `skippedHeartbeat`, `soreThroat`, `vaginalDryness`, `vomiting`, `wheezing`

### Not possible

- `health.logMedicationDose` – Log a medication dose: iOS 26 opened medications to apps read-only: HKUserAnnotatedMedication and HKMedicationDoseEvent can be read with per-object authorization, but the SDK has no way for third-party apps to create dose events (no public initializer, not in the share types). Unclear for iOS 27 betas; recheck when the SDK documents writing.
- `health.deleteOthers` – Delete other apps' Health data: HealthKit only lets an app delete samples it saved itself; Orbit additionally limits deleting to samples saved by the Orbit app that asks (health.undoLast).
- `health.clinical` – Write health records, ECGs, audiograms, cycle tracking predictions or Activity ring goals: Clinical records and ECGs are read-only; audiograms and other device-measured types are out of scope for manual entry; Activity goals belong to the Fitness app.
- `location.set` – Change the location: Core Location reports where the device is; no API lets an app set it.
- `motion.write` – Write motion and fitness data: Core Motion is read-only (activity and pedometer history come from the motion coprocessor). Steps can only be added through Health.
- `battery.write` – Change battery or charging settings: UIDevice battery state is read-only; Low Power Mode and charging limits are Settings-only.
- `weather.write` – Change weather data: Weather is fetched from Open-Meteo; there is nothing to write.
- `apps.data` – Change other apps' data or settings (Focus, Screen Time, Wi-Fi, alarms): iOS sandboxes apps. Run a Shortcut by name (system.runShortcut) for what Shortcuts can do; Focus and alarms need App Intents the owner sets up there.
<!-- actions:end -->

## Data keys

<!-- data-keys:begin -->
<!-- Generated from docs/data-bindings.json by scripts/generate-bindings.mjs. Do not edit. -->
Values are stored in a fixed unit; `{key:unit}` shows a number in its key's display in the
device's region, `{key:duration}` shows seconds as hours and minutes.

| Display | |
|---|---|
| `count` | Whole number: 6.843 |
| `decimal` | One fraction digit: 23,4 |
| `percent` | A fraction as percent: 0.97 → 97 % |
| `duration` | Seconds as hours and minutes: 7 Std., 32 Min. |
| `distance` | Meters as km, or mi where the region uses miles: 4,2 km |
| `height` | Meters as m, or feet and inches: 1,80 m |
| `length` | Meters as cm or m, or inches: 74 cm |
| `weight` | Kilograms as kg, or lb in the US: 72,5 kg |
| `energy` | Kilocalories: 420 kcal |
| `temperature` | Degrees Celsius as °C, or °F in the US: 36,6 °C |
| `speed` | Meters per second as km/h, or mph where the region uses miles: 5,2 km/h |
| `water` | Milliliters as ml or l, or fl oz in the US: 1,5 l |
| `swimDistance` | Meters as m, or yd in the US: 1.500 m |
| `depth` | Meters as m, or ft in the US: 12,5 m |
| `symbol` | The number with the unit symbol given for the key: 62 /min |

### Datum und Uhrzeit

| Key | Kind | Display | |
|---|---|---|---|
| `date.now` | date | – | The time the view is drawn (the widget entry's date). |

### Schritte

Today's steps from HealthKit and, while the app is open, the motion coprocessor.

| Key | Kind | Display | |
|---|---|---|---|
| `health.steps.today` | number | count | Steps since midnight (HealthKit, CoreMotion while the app is open). Reads 0 after midnight until new data arrives. |
| `health.steps.goal` | number | count | Daily step goal (10 000). |
| `health.steps.progress` | number | percent | `today / goal`, for `percent`. Reads 0 after midnight until new data arrives. |
| `health.steps.updated` | date | – | When the step count was last updated. |

### Schlaf

Last night: the latest sleep session that ended in the last 24 hours with at least 3 hours asleep, else the longest one that ended in that time. Samples from all sources are merged first: where they overlap, awake wins over a sleep stage (when any source saw the owner awake, that time counts as awake), a stage over unspecified sleep, unspecified sleep over in bed, so no time counts twice. Samples less than an hour apart belong to one session. The values read as missing 24 hours after the session ended.

| Key | Kind | Display | |
|---|---|---|---|
| `health.sleep.asleep` | number | duration | Time asleep last night (all stages). |
| `health.sleep.inBed` | number | duration | Time any sample of last night's session covers: in bed, asleep or awake. |
| `health.sleep.bedtime` | date | – | When last night's session started. |
| `health.sleep.wakeTime` | date | – | When last night's session ended. |
| `health.sleep.core` | number | duration | Core sleep last night. |
| `health.sleep.deep` | number | duration | Deep sleep last night. |
| `health.sleep.rem` | number | duration | REM sleep last night. |
| `health.sleep.awake` | number | duration | Time awake during last night's session. |
| `health.sleep.asleepAvg7d` | number | duration | Average time asleep per night over the last 7 days (the main session of each day that has one). |

### Trainings

| Key | Kind | Display | |
|---|---|---|---|
| `health.workout.last.type` | text | – | Activity of the latest workout, in German (`Laufen`). |
| `health.workout.last.start` | date | – | When the latest workout started. |
| `health.workout.last.end` | date | – | When the latest workout ended. |
| `health.workout.last.duration` | number | duration | Duration of the latest workout. |
| `health.workout.last.activeEnergy` | number | energy | Active energy of the latest workout. |
| `health.workout.last.distance` | number | distance | Distance of the latest workout; missing for workouts without one. |
| `health.workout.today.count` | number | count | Workouts since midnight. |
| `health.workout.today.duration` | number | duration | Workout time since midnight. |
| `health.workout.week.count` | number | count | Workouts this calendar week (the region's first weekday). |
| `health.workout.week.duration` | number | duration | Workout time this calendar week. |
| `health.workout.week.activeEnergy` | number | energy | Active energy of this calendar week's workouts. |

### Aktivitätsringe

Today's Activity rings, as the Fitness app shows them. The Move ring counts active calories or, in the Move time mode (`health.characteristic.activityMoveMode`), minutes.

| Key | Kind | Display | |
|---|---|---|---|
| `health.activity.move` | number | energy | Move ring in calories: active energy today; missing when the owner uses Move time instead. |
| `health.activity.moveGoal` | number | energy | Move goal in calories; missing when the owner uses Move time instead. |
| `health.activity.moveTime` | number | duration | Move ring in minutes (the Move time mode): move time today; missing in the calorie mode. |
| `health.activity.moveTimeGoal` | number | duration | Move time goal; missing in the calorie mode. |
| `health.activity.moveProgress` | number | percent | Move ring progress in whichever mode the owner uses (1 = closed), for `percent` or a ring with goal 1. |
| `health.activity.exercise` | number | duration | Exercise ring: exercise time today. |
| `health.activity.exerciseGoal` | number | duration | Exercise goal. |
| `health.activity.stand` | number | count | Stand ring: stand hours today. |
| `health.activity.standGoal` | number | count | Stand goal in hours. |

### Profil

What the owner entered in the Health profile; texts are German.

| Key | Kind | Display | |
|---|---|---|---|
| `health.characteristic.dateOfBirth` | date | – | Date of birth. |
| `health.characteristic.age` | number | count | Age in years. |
| `health.characteristic.biologicalSex` | text | – | `weiblich`, `männlich` or `divers`. |
| `health.characteristic.bloodType` | text | – | Blood type, e.g. `A+`. |
| `health.characteristic.fitzpatrickSkinType` | text | – | Skin type `I` to `VI`. |
| `health.characteristic.wheelchairUse` | text | – | `ja` or `nein`. |
| `health.characteristic.activityMoveMode` | text | – | `Aktivkalorien` or `Bewegungsminuten`. |

### Gefühle und Stimmung

State of mind entries from the Health app's mood log (momentary emotions and daily moods). Valence runs from -1 (very unpleasant) to 1 (very pleasant); texts are German.

| Key | Kind | Display | |
|---|---|---|---|
| `health.stateOfMind.latest.valence` | number | decimal | Valence of the latest entry, -1 to 1. |
| `health.stateOfMind.latest.feeling` | text | – | The latest entry's valence in words: `sehr unangenehm` to `sehr angenehm`. |
| `health.stateOfMind.latest.kind` | text | – | `Gefühl` (a momentary emotion) or `Tagesstimmung` (a daily mood). |
| `health.stateOfMind.latest.labels` | text | – | The latest entry's labels, e.g. `Ruhig, Dankbar`; missing without labels. |
| `health.stateOfMind.latest.associations` | text | – | What the latest entry relates to, e.g. `Arbeit, Familie`; missing without any. |
| `health.stateOfMind.latest.date` | date | – | When the latest entry was logged. |
| `health.stateOfMind.count7d` | number | count | Entries in the 7 days before today. |
| `health.stateOfMind.valenceAvg7d` | number | decimal | Average valence of the entries in the 7 days before today. |

### Fragebögen zur psychischen Gesundheit

The latest anxiety (GAD-7) and depression (PHQ-9) questionnaires from the Health app; risk texts are German.

| Key | Kind | Display | |
|---|---|---|---|
| `health.gad7.score` | number | count | Score of the latest GAD-7 questionnaire, 0 to 21. |
| `health.gad7.risk` | text | – | Its anxiety risk: `minimal`, `leicht`, `mittelgradig` or `schwer`. |
| `health.gad7.date` | date | – | When it was filled in. |
| `health.phq9.score` | number | count | Score of the latest PHQ-9 questionnaire, 0 to 27. |
| `health.phq9.risk` | text | – | Its depression risk: `minimal`, `leicht`, `mittelgradig`, `mittelgradig bis schwer` or `schwer`. |
| `health.phq9.date` | date | – | When it was filled in. |

### EKG

Electrocardiograms recorded with the ECG app on Apple Watch; texts are German.

| Key | Kind | Display | |
|---|---|---|---|
| `health.ecg.latest.classification` | text | – | Result of the latest ECG, e.g. `Sinusrhythmus`, `Vorhofflimmern` or `Nicht eindeutig: hohe Herzfrequenz`. |
| `health.ecg.latest.averageHeartRate` | number | symbol | Average heart rate during the latest ECG. |
| `health.ecg.latest.symptoms` | text | – | `Symptome` or `keine Symptome`, as entered after the latest ECG; missing when nothing was entered. |
| `health.ecg.latest.date` | date | – | When the latest ECG was recorded. |
| `health.ecg.count7d` | number | count | ECGs in the 7 days before today. |

### Hörtests und Herzschlagreihen

Audiograms and beat-to-beat heartbeat series have no single value to show; these keys say when the latest was recorded.

| Key | Kind | Display | |
|---|---|---|---|
| `health.audiogram.latestDate` | date | – | When the latest hearing test (audiogram) was taken. |
| `health.heartbeatSeries.latestDate` | date | – | When the latest heartbeat series was recorded (Apple Watch records them with HRV and irregular-rhythm checks). |

### Medikamente

Medications from the Health app and their logged doses. iOS shares them only after the separate step „Medikamente & Sehhilfen freigeben“, where the owner picks each medication; until then and for unshared medications these keys are missing. HealthKit does not share schedules, so there is no next-dose key.

| Key | Kind | Display | |
|---|---|---|---|
| `health.medications.active.count` | number | count | Shared medications that are not archived. |
| `health.medications.active.names` | text | – | Their names (the nickname when set), e.g. `Ibuprofen, Vitamin D`. |
| `health.medications.today.scheduled` | number | count | Scheduled doses whose scheduled time is today, logged or not; doses taken as needed count by when they were logged. |
| `health.medications.today.taken` | number | count | Doses scheduled for today that were marked as taken, plus doses taken as needed today (by when they were logged). |
| `health.medications.today.skipped` | number | count | Doses scheduled for today that were marked as skipped. |
| `health.medications.today.missed` | number | count | Scheduled doses of today whose reminder got no answer; doses not logged yet do not count. |
| `health.medications.lastTaken.name` | text | – | The medication of the latest dose marked as taken. |
| `health.medications.lastTaken.date` | date | – | When that dose was taken. |

### Sehhilfen

Glasses and contact lens prescriptions from the Health app. iOS shares them only after the step „Medikamente & Sehhilfen freigeben“, where the owner picks each prescription.

| Key | Kind | Display | |
|---|---|---|---|
| `health.visionPrescription.latest.type` | text | – | `Brille` or `Kontaktlinsen`. |
| `health.visionPrescription.latest.issued` | date | – | When the latest prescription was issued. |
| `health.visionPrescription.latest.expires` | date | – | When it expires; missing without an expiry date. |

### Calendar

Read with EventKit once calendar access is allowed; widgets read the calendar themselves. Keys a source leaves out (fewer than three events) read as missing.

| Key | Kind | Display | |
|---|---|---|---|
| `calendar.next.title` | text | – | The next timed event that has not ended (today or tomorrow, a running one included): its title. |
| `calendar.next.start` | date | – | Its start. |
| `calendar.next.end` | date | – | Its end. |
| `calendar.next.location` | text | – | Its location, if set. |
| `calendar.next.calendar` | text | – | The name of its calendar. |
| `calendar.next.color` | text | – | Its calendar color as `#RRGGBB`. |
| `calendar.next2.title` | text | – | The second timed event that has not ended (today or tomorrow, a running one included): its title. |
| `calendar.next2.start` | date | – | Its start. |
| `calendar.next2.end` | date | – | Its end. |
| `calendar.next2.location` | text | – | Its location, if set. |
| `calendar.next2.calendar` | text | – | The name of its calendar. |
| `calendar.next2.color` | text | – | Its calendar color as `#RRGGBB`. |
| `calendar.next3.title` | text | – | The third timed event that has not ended (today or tomorrow, a running one included): its title. |
| `calendar.next3.start` | date | – | Its start. |
| `calendar.next3.end` | date | – | Its end. |
| `calendar.next3.location` | text | – | Its location, if set. |
| `calendar.next3.calendar` | text | – | The name of its calendar. |
| `calendar.next3.color` | text | – | Its calendar color as `#RRGGBB`. |
| `calendar.today.count` | number | count | Events today, all-day events included. |
| `calendar.today.remaining` | number | count | Events today that have not ended. |
| `calendar.tomorrow.count` | number | count | Events tomorrow. |
| `calendar.freeUntil` | date | – | While no timed event is running: the start of the next one (today or tomorrow). |
| `calendar.busyUntil` | date | – | While a timed event is running: its end, extended by events that follow without a gap. |

### Reminders

Open reminders from all lists, read with EventKit; widgets read them themselves.

| Key | Kind | Display | |
|---|---|---|---|
| `reminders.open.count` | number | count | Open reminders. |
| `reminders.today.count` | number | count | Open reminders due today or earlier, like the Today list. |
| `reminders.overdue.count` | number | count | Open reminders past their due time; one with a date but no time is overdue after its day. |
| `reminders.next.title` | text | – | The next open reminder by due date (overdue ones first): its title. |
| `reminders.next.due` | date | – | Its due date. |
| `reminders.next.list` | text | – | Its list. |
| `reminders.next2.title` | text | – | The second open reminder by due date (overdue ones first): its title. |
| `reminders.next2.due` | date | – | Its due date. |
| `reminders.next2.list` | text | – | Its list. |
| `reminders.next3.title` | text | – | The third open reminder by due date (overdue ones first): its title. |
| `reminders.next3.due` | date | – | Its due date. |
| `reminders.next3.list` | text | – | Its list. |

### Birthdays

Birthdays from Contacts, read by the app and cached for widgets.

| Key | Kind | Display | |
|---|---|---|---|
| `contacts.birthdays.count` | number | count | Contacts' birthdays in the next 30 days, today included. |
| `contacts.birthdays.next.name` | text | – | The next birthday within 30 days: the contact's name. |
| `contacts.birthdays.next.date` | date | – | The day of the birthday; 29 February falls on 28 February in other years. |
| `contacts.birthdays.next.days` | number | count | Days until it, 0 is today. |
| `contacts.birthdays.next.age` | number | count | The age reached, when the birth year is known. |
| `contacts.birthdays.next2.name` | text | – | The second birthday within 30 days: the contact's name. |
| `contacts.birthdays.next2.date` | date | – | The day of the birthday; 29 February falls on 28 February in other years. |
| `contacts.birthdays.next2.days` | number | count | Days until it, 0 is today. |
| `contacts.birthdays.next2.age` | number | count | The age reached, when the birth year is known. |
| `contacts.birthdays.next3.name` | text | – | The third birthday within 30 days: the contact's name. |
| `contacts.birthdays.next3.date` | date | – | The day of the birthday; 29 February falls on 28 February in other years. |
| `contacts.birthdays.next3.days` | number | count | Days until it, 0 is today. |
| `contacts.birthdays.next3.age` | number | count | The age reached, when the birth year is known. |

### Location

The device location while the app is open (when-in-use access), reverse-geocoded.

| Key | Kind | Display | |
|---|---|---|---|
| `location.place` | text | – | The town or city of the last known location. |
| `location.name` | text | – | A short address or place name there. |
| `location.latitude` | number | decimal | Its latitude in degrees. |
| `location.longitude` | number | decimal | Its longitude in degrees. |
| `location.updated` | date | – | When the location was determined. |

### Weather

A 2-day Open-Meteo forecast for the last known location (rounded to about 1 km), fetched at most every 30 minutes by the app or a widget. Values follow the hour and day of the view's date.

| Key | Kind | Display | |
|---|---|---|---|
| `weather.temperature` | number | temperature | Temperature this hour. |
| `weather.condition` | text | – | The condition, e.g. `Light rain`. |
| `weather.symbol` | text | – | An SF Symbol name for the condition (night variants at night). |
| `weather.code` | number | count | The WMO weather code. |
| `weather.high` | number | temperature | Today's high. |
| `weather.low` | number | temperature | Today's low. |
| `weather.precipitation` | number | percent | Today's highest chance of precipitation. |
| `weather.sunrise` | date | – | Today's sunrise. |
| `weather.sunset` | date | – | Today's sunset. |
| `weather.updated` | date | – | When the forecast was fetched. |

### Motion

Core Motion's activity detection while the app is open.

| Key | Kind | Display | |
|---|---|---|---|
| `motion.activity` | text | – | The current activity: `Still`, `Walking`, `Running`, `Cycling`, `Driving` or `Unknown`. Missing 30 minutes after the app last saw it. |
| `motion.activity.symbol` | text | – | An SF Symbol name for it. |
| `motion.updated` | date | – | When the activity was detected. |

### Battery

The device battery; widgets read it themselves.

| Key | Kind | Display | |
|---|---|---|---|
| `device.battery.level` | number | percent | Battery charge. |
| `device.battery.state` | text | – | `Charging`, `Full`, `On battery` or `Unknown`. |
| `device.battery.charging` | number | count | 1 while plugged in, else 0. |

### Health data by type

Every readable HealthKit quantity and category type is a key `health.<type>.<aggregation>`, for
example `health.restingHeartRate.latest` or `health.dietaryWater.today`. Which aggregations a
type has depends on how HealthKit adds up its samples. Days, weeks and midnight follow the
device's calendar and time zone.

Quantities that add up (`cumulative`, such as steps or energy):

| Aggregation | Kind | |
|---|---|---|
| `today` | number | Sum since midnight; 0 after midnight until new data arrives. |
| `yesterday` | number | Sum of yesterday. |
| `sum7d` | number | Sum of the 7 days before today. |
| `avg7d` | number | Daily average of the 7 days before today. |

Quantities that are measured (`discrete`, such as heart rate or weight):

| Aggregation | Kind | |
|---|---|---|
| `latest` | number | The latest sample. |
| `latestDate` | date | When the latest sample was taken. |
| `todayAvg` | number | Average since midnight. |
| `todayMin` | number | Lowest since midnight. |
| `todayMax` | number | Highest since midnight. |
| `avg7d` | number | Average of the 7 days before today. |
| `min7d` | number | Lowest of the 7 days before today. |
| `max7d` | number | Highest of the 7 days before today. |

Category types (entries such as mindful sessions, symptoms or notifications):

| Aggregation | Kind | |
|---|---|---|
| `countToday` | number (count) | Entries since midnight; 0 after midnight until new data arrives. |
| `count7d` | number (count) | Entries in the 7 days before today. |
| `durationToday` | number (duration) | Time the entries since midnight cover, overlaps counted once. |
| `duration7d` | number (duration) | Time the entries of the 7 days before today cover. |
| `latestDate` | date | When the latest entry started. |

Category types with value texts (listed below) also have:

| Aggregation | Kind | |
|---|---|---|
| `latestValue` | text | The latest entry's value in German, e.g. `leicht` or `Perimenopause`; only types with value texts below have it. |

**Aktivität**

| Type | | Aggregation | Display |
|---|---|---|---|
| `stepCount` | Schritte | cumulative | count |
| `distanceWalkingRunning` | Gehen und Laufen (Strecke) | cumulative | distance |
| `distanceCycling` | Radfahren (Strecke) | cumulative | distance |
| `distanceWheelchair` | Rollstuhl (Strecke) | cumulative | distance |
| `distanceSwimming` | Schwimmen (Strecke) | cumulative | swimDistance |
| `distanceDownhillSnowSports` | Wintersport (Strecke) | cumulative | distance |
| `distanceRowing` | Rudern (Strecke) | cumulative | distance |
| `distancePaddleSports` | Paddeln (Strecke) | cumulative | distance |
| `distanceCrossCountrySkiing` | Skilanglauf (Strecke) | cumulative | distance |
| `distanceSkatingSports` | Eislaufen (Strecke) | cumulative | distance |
| `flightsClimbed` | Etagen | cumulative | count |
| `nikeFuel` | NikeFuel | cumulative | count |
| `pushCount` | Rollstuhlschübe | cumulative | count |
| `swimmingStrokeCount` | Schwimmzüge | cumulative | count |
| `activeEnergyBurned` | Aktivenergie | cumulative | energy |
| `basalEnergyBurned` | Ruheenergie | cumulative | energy |
| `appleExerciseTime` | Trainingszeit | cumulative | duration |
| `appleMoveTime` | Bewegungszeit | cumulative | duration |
| `appleStandTime` | Stehzeit | cumulative | duration |
| `timeInDaylight` | Zeit im Tageslicht | cumulative | duration |
| `vo2Max` | Cardiofitness (VO₂max) | discrete | symbol (ml/(kg·min)) |
| `walkingSpeed` | Gehgeschwindigkeit | discrete | speed |
| `walkingStepLength` | Schrittlänge | discrete | length |
| `walkingAsymmetryPercentage` | Gangasymmetrie | discrete | percent |
| `walkingDoubleSupportPercentage` | Doppelstandphase | discrete | percent |
| `appleWalkingSteadiness` | Gehsicherheit | discrete | percent |
| `sixMinuteWalkTestDistance` | Sechs-Minuten-Gehtest | discrete | distance |
| `stairAscentSpeed` | Treppensteigen (aufwärts) | discrete | speed |
| `stairDescentSpeed` | Treppensteigen (abwärts) | discrete | speed |
| `runningSpeed` | Laufgeschwindigkeit | discrete | speed |
| `runningStrideLength` | Schrittlänge beim Laufen | discrete | length |
| `runningPower` | Laufleistung | discrete | symbol (W) |
| `runningGroundContactTime` | Bodenkontaktzeit | discrete | symbol (ms) |
| `runningVerticalOscillation` | Vertikale Bewegung beim Laufen | discrete | length |
| `cyclingSpeed` | Radgeschwindigkeit | discrete | speed |
| `cyclingPower` | Radleistung | discrete | symbol (W) |
| `cyclingFunctionalThresholdPower` | Funktionelle Schwellenleistung | discrete | symbol (W) |
| `cyclingCadence` | Trittfrequenz | discrete | symbol (/min) |
| `crossCountrySkiingSpeed` | Skilanglauf (Tempo) | discrete | speed |
| `paddleSportsSpeed` | Paddeln (Tempo) | discrete | speed |
| `rowingSpeed` | Rudern (Tempo) | discrete | speed |
| `physicalEffort` | Körperliche Anstrengung | discrete | symbol (kcal/(kg·h)) |
| `workoutEffortScore` | Trainingsanstrengung | discrete | decimal |
| `estimatedWorkoutEffortScore` | Geschätzte Trainingsanstrengung | discrete | decimal |
| `underwaterDepth` | Tauchtiefe | discrete | depth |
| `waterTemperature` | Wassertemperatur | discrete | temperature |

**Körpermaße**

| Type | | Aggregation | Display |
|---|---|---|---|
| `height` | Größe | discrete | height |
| `bodyMass` | Gewicht | discrete | weight |
| `bodyMassIndex` | Body-Mass-Index | discrete | decimal |
| `leanBodyMass` | Fettfreie Körpermasse | discrete | weight |
| `bodyFatPercentage` | Körperfettanteil | discrete | percent |
| `waistCircumference` | Taillenumfang | discrete | length |
| `bodyTemperature` | Körpertemperatur | discrete | temperature |
| `basalBodyTemperature` | Basaltemperatur | discrete | temperature |
| `appleSleepingWristTemperature` | Handgelenktemperatur im Schlaf | discrete | temperature |

**Herz und Vitalwerte**

| Type | | Aggregation | Display |
|---|---|---|---|
| `heartRate` | Herzfrequenz | discrete | symbol (/min) |
| `restingHeartRate` | Ruhepuls | discrete | symbol (/min) |
| `walkingHeartRateAverage` | Gehpuls | discrete | symbol (/min) |
| `heartRateVariabilitySDNN` | Herzfrequenzvariabilität | discrete | symbol (ms) |
| `heartRateVariabilityRMSSD` | Herzfrequenzvariabilität (RMSSD) | discrete | symbol (ms) |
| `heartRateRecoveryOneMinute` | Herzfrequenzerholung | discrete | symbol (/min) |
| `atrialFibrillationBurden` | Vorhofflimmern-Anteil | discrete | percent |
| `oxygenSaturation` | Blutsauerstoff | discrete | percent |
| `respiratoryRate` | Atemfrequenz | discrete | symbol (/min) |
| `bloodPressureSystolic` | Blutdruck (systolisch) | discrete | symbol (mmHg) |
| `bloodPressureDiastolic` | Blutdruck (diastolisch) | discrete | symbol (mmHg) |
| `bloodGlucose` | Blutzucker | discrete | symbol (mg/dl) |
| `insulinDelivery` | Insulin | cumulative | symbol (IE) |
| `bloodAlcoholContent` | Blutalkohol | discrete | percent |
| `numberOfAlcoholicBeverages` | Alkoholische Getränke | cumulative | count |
| `electrodermalActivity` | Elektrodermale Aktivität | discrete | symbol (µS) |
| `forcedExpiratoryVolume1` | Einsekundenkapazität (FEV1) | discrete | symbol (l) |
| `forcedVitalCapacity` | Forcierte Vitalkapazität | discrete | symbol (l) |
| `peakExpiratoryFlowRate` | Peak-Flow | discrete | symbol (l/min) |
| `inhalerUsage` | Inhalator-Anwendungen | cumulative | count |
| `numberOfTimesFallen` | Stürze | cumulative | count |
| `peripheralPerfusionIndex` | Perfusionsindex | discrete | percent |
| `appleSleepingBreathingDisturbances` | Atemstörungen im Schlaf | discrete | decimal |
| `environmentalAudioExposure` | Umgebungslautstärke | discrete | symbol (dB) |
| `headphoneAudioExposure` | Kopfhörerlautstärke | discrete | symbol (dB) |
| `environmentalSoundReduction` | Geräuschreduzierung | discrete | symbol (dB) |
| `uvExposure` | UV-Belastung | discrete | decimal |

**Ernährung**

| Type | | Aggregation | Display |
|---|---|---|---|
| `dietaryEnergyConsumed` | Nahrungsenergie | cumulative | energy |
| `dietaryWater` | Wasser | cumulative | water |
| `dietaryCaffeine` | Koffein | cumulative | symbol (mg) |
| `dietaryProtein` | Protein | cumulative | symbol (g) |
| `dietaryCarbohydrates` | Kohlenhydrate | cumulative | symbol (g) |
| `dietaryFiber` | Ballaststoffe | cumulative | symbol (g) |
| `dietarySugar` | Zucker | cumulative | symbol (g) |
| `dietaryFatTotal` | Fett | cumulative | symbol (g) |
| `dietaryFatSaturated` | Gesättigte Fettsäuren | cumulative | symbol (g) |
| `dietaryFatMonounsaturated` | Einfach ungesättigte Fettsäuren | cumulative | symbol (g) |
| `dietaryFatPolyunsaturated` | Mehrfach ungesättigte Fettsäuren | cumulative | symbol (g) |
| `dietaryCholesterol` | Cholesterin | cumulative | symbol (mg) |
| `dietarySodium` | Natrium | cumulative | symbol (mg) |
| `dietaryPotassium` | Kalium | cumulative | symbol (mg) |
| `dietaryCalcium` | Calcium | cumulative | symbol (mg) |
| `dietaryIron` | Eisen | cumulative | symbol (mg) |
| `dietaryMagnesium` | Magnesium | cumulative | symbol (mg) |
| `dietaryPhosphorus` | Phosphor | cumulative | symbol (mg) |
| `dietaryZinc` | Zink | cumulative | symbol (mg) |
| `dietaryCopper` | Kupfer | cumulative | symbol (mg) |
| `dietaryManganese` | Mangan | cumulative | symbol (mg) |
| `dietaryChloride` | Chlorid | cumulative | symbol (mg) |
| `dietarySelenium` | Selen | cumulative | symbol (µg) |
| `dietaryIodine` | Jod | cumulative | symbol (µg) |
| `dietaryChromium` | Chrom | cumulative | symbol (µg) |
| `dietaryMolybdenum` | Molybdän | cumulative | symbol (µg) |
| `dietaryVitaminA` | Vitamin A | cumulative | symbol (µg) |
| `dietaryVitaminB6` | Vitamin B6 | cumulative | symbol (mg) |
| `dietaryVitaminB12` | Vitamin B12 | cumulative | symbol (µg) |
| `dietaryVitaminC` | Vitamin C | cumulative | symbol (mg) |
| `dietaryVitaminD` | Vitamin D | cumulative | symbol (µg) |
| `dietaryVitaminE` | Vitamin E | cumulative | symbol (mg) |
| `dietaryVitaminK` | Vitamin K | cumulative | symbol (µg) |
| `dietaryThiamin` | Thiamin (B1) | cumulative | symbol (mg) |
| `dietaryRiboflavin` | Riboflavin (B2) | cumulative | symbol (mg) |
| `dietaryNiacin` | Niacin (B3) | cumulative | symbol (mg) |
| `dietaryPantothenicAcid` | Pantothensäure | cumulative | symbol (mg) |
| `dietaryFolate` | Folat | cumulative | symbol (µg) |
| `dietaryBiotin` | Biotin | cumulative | symbol (µg) |

Category types:

**Aktivität und Achtsamkeit**

| Type | | Value texts |
|---|---|---|
| `appleStandHour` | Stehstunden | `gestanden`, `nicht gestanden` |
| `mindfulSession` | Achtsamkeit | – |
| `handwashingEvent` | Händewaschen | – |
| `toothbrushingEvent` | Zähneputzen | – |

**Mitteilungen**

| Type | | Value texts |
|---|---|---|
| `highHeartRateEvent` | Hohe Herzfrequenz | – |
| `lowHeartRateEvent` | Niedrige Herzfrequenz | – |
| `irregularHeartRhythmEvent` | Unregelmäßiger Herzrhythmus | – |
| `lowCardioFitnessEvent` | Niedrige Cardiofitness | – |
| `appleWalkingSteadinessEvent` | Gehsicherheit (Mitteilung) | `niedrig`, `sehr niedrig`, `weiterhin niedrig`, `weiterhin sehr niedrig` |
| `environmentalAudioExposureEvent` | Laute Umgebung | – |
| `headphoneAudioExposureEvent` | Laute Kopfhörer | – |
| `sleepApneaEvent` | Atemaussetzer im Schlaf | – |
| `hypertensionEvent` | Bluthochdruck | – |

**Zyklus**

| Type | | Value texts |
|---|---|---|
| `menstrualFlow` | Menstruation | `Blutung`, `leicht`, `mittel`, `stark`, `keine` |
| `intermenstrualBleeding` | Zwischenblutung | – |
| `infrequentMenstrualCycles` | Seltene Zyklen | – |
| `irregularMenstrualCycles` | Unregelmäßige Zyklen | – |
| `persistentIntermenstrualBleeding` | Anhaltende Zwischenblutung | – |
| `prolongedMenstrualPeriods` | Verlängerte Periode | – |
| `ovulationTestResult` | Ovulationstest | `negativ`, `LH-Anstieg`, `unklar`, `Östrogenanstieg` |
| `pregnancyTestResult` | Schwangerschaftstest | `negativ`, `positiv`, `unklar` |
| `progesteroneTestResult` | Progesterontest | `negativ`, `positiv`, `unklar` |
| `cervicalMucusQuality` | Zervixschleim | `trocken`, `klebrig`, `cremig`, `wässrig`, `spinnbar` |
| `sexualActivity` | Sexuelle Aktivität | – |
| `contraceptive` | Verhütung | `nicht angegeben`, `Implantat`, `Spritze`, `Spirale`, `Vaginalring`, `Pille`, `Pflaster` |
| `pregnancy` | Schwangerschaft | – |
| `lactation` | Stillzeit | – |
| `bleedingAfterPregnancy` | Blutung nach der Schwangerschaft | `Blutung`, `leicht`, `mittel`, `stark`, `keine` |
| `bleedingDuringPregnancy` | Blutung in der Schwangerschaft | `Blutung`, `leicht`, `mittel`, `stark`, `keine` |
| `menopausalState` | Menopause | `Menopause`, `Perimenopause`, `keine` |
| `bleedingAfterMenopause` | Blutung nach der Menopause | `Blutung`, `leicht`, `mittel`, `stark`, `keine` |

**Symptome** – Entries marked as not present are not counted.

| Type | | Value texts |
|---|---|---|
| `abdominalCramps` | Bauchkrämpfe | `vorhanden`, `nicht vorhanden`, `leicht`, `mittel`, `stark` |
| `acne` | Akne | `vorhanden`, `nicht vorhanden`, `leicht`, `mittel`, `stark` |
| `appetiteChanges` | Appetitveränderungen | `verändert`, `unverändert`, `weniger`, `mehr` |
| `bladderIncontinence` | Blasenschwäche | `vorhanden`, `nicht vorhanden`, `leicht`, `mittel`, `stark` |
| `bloating` | Blähungen | `vorhanden`, `nicht vorhanden`, `leicht`, `mittel`, `stark` |
| `breastPain` | Brustschmerzen | `vorhanden`, `nicht vorhanden`, `leicht`, `mittel`, `stark` |
| `chestTightnessOrPain` | Engegefühl in der Brust | `vorhanden`, `nicht vorhanden`, `leicht`, `mittel`, `stark` |
| `chills` | Schüttelfrost | `vorhanden`, `nicht vorhanden`, `leicht`, `mittel`, `stark` |
| `constipation` | Verstopfung | `vorhanden`, `nicht vorhanden`, `leicht`, `mittel`, `stark` |
| `coughing` | Husten | `vorhanden`, `nicht vorhanden`, `leicht`, `mittel`, `stark` |
| `diarrhea` | Durchfall | `vorhanden`, `nicht vorhanden`, `leicht`, `mittel`, `stark` |
| `dizziness` | Schwindel | `vorhanden`, `nicht vorhanden`, `leicht`, `mittel`, `stark` |
| `drySkin` | Trockene Haut | `vorhanden`, `nicht vorhanden`, `leicht`, `mittel`, `stark` |
| `fainting` | Ohnmacht | `vorhanden`, `nicht vorhanden`, `leicht`, `mittel`, `stark` |
| `fatigue` | Erschöpfung | `vorhanden`, `nicht vorhanden`, `leicht`, `mittel`, `stark` |
| `fever` | Fieber | `vorhanden`, `nicht vorhanden`, `leicht`, `mittel`, `stark` |
| `generalizedBodyAche` | Gliederschmerzen | `vorhanden`, `nicht vorhanden`, `leicht`, `mittel`, `stark` |
| `hairLoss` | Haarausfall | `vorhanden`, `nicht vorhanden`, `leicht`, `mittel`, `stark` |
| `headache` | Kopfschmerzen | `vorhanden`, `nicht vorhanden`, `leicht`, `mittel`, `stark` |
| `heartburn` | Sodbrennen | `vorhanden`, `nicht vorhanden`, `leicht`, `mittel`, `stark` |
| `hotFlashes` | Hitzewallungen | `vorhanden`, `nicht vorhanden`, `leicht`, `mittel`, `stark` |
| `lossOfSmell` | Geruchsverlust | `vorhanden`, `nicht vorhanden`, `leicht`, `mittel`, `stark` |
| `lossOfTaste` | Geschmacksverlust | `vorhanden`, `nicht vorhanden`, `leicht`, `mittel`, `stark` |
| `lowerBackPain` | Schmerzen im unteren Rücken | `vorhanden`, `nicht vorhanden`, `leicht`, `mittel`, `stark` |
| `memoryLapse` | Gedächtnislücken | `vorhanden`, `nicht vorhanden`, `leicht`, `mittel`, `stark` |
| `moodChanges` | Stimmungsschwankungen | `vorhanden`, `nicht vorhanden` |
| `nausea` | Übelkeit | `vorhanden`, `nicht vorhanden`, `leicht`, `mittel`, `stark` |
| `nightSweats` | Nachtschweiß | `vorhanden`, `nicht vorhanden`, `leicht`, `mittel`, `stark` |
| `pelvicPain` | Beckenschmerzen | `vorhanden`, `nicht vorhanden`, `leicht`, `mittel`, `stark` |
| `rapidPoundingOrFlutteringHeartbeat` | Herzrasen oder -flattern | `vorhanden`, `nicht vorhanden`, `leicht`, `mittel`, `stark` |
| `runnyNose` | Laufende Nase | `vorhanden`, `nicht vorhanden`, `leicht`, `mittel`, `stark` |
| `shortnessOfBreath` | Kurzatmigkeit | `vorhanden`, `nicht vorhanden`, `leicht`, `mittel`, `stark` |
| `sinusCongestion` | Verstopfte Nebenhöhlen | `vorhanden`, `nicht vorhanden`, `leicht`, `mittel`, `stark` |
| `skippedHeartbeat` | Herzstolpern | `vorhanden`, `nicht vorhanden`, `leicht`, `mittel`, `stark` |
| `sleepChanges` | Schlafveränderungen | `vorhanden`, `nicht vorhanden` |
| `soreThroat` | Halsschmerzen | `vorhanden`, `nicht vorhanden`, `leicht`, `mittel`, `stark` |
| `vaginalDryness` | Scheidentrockenheit | `vorhanden`, `nicht vorhanden`, `leicht`, `mittel`, `stark` |
| `vomiting` | Erbrechen | `vorhanden`, `nicht vorhanden`, `leicht`, `mittel`, `stark` |
| `wheezing` | Pfeifende Atmung | `vorhanden`, `nicht vorhanden`, `leicht`, `mittel`, `stark` |

Not available:

- Clinical records and documents (allergies, conditions, lab results, medications from providers, immunizations, procedures, vital signs, notes, coverage, CDA documents): reading them needs the Health Records capability in Orbit's entitlements and a regenerated provisioning profile; planned for a later signing batch.
- Blood pressure and food correlations: they only group samples the keys above already read (`bloodPressureSystolic`, `bloodPressureDiastolic`, the `dietary` types).
- Workout routes: GPS tracks have no single value to show; `health.workout.last.distance` covers the distance.
- Verifiable health records (vaccination certificates): HealthKit hands them out only one at a time through its own sheet, not to a widget.
- Sleep analysis is not a generic category type: the `health.sleep.*` keys above cover it.
<!-- data-keys:end -->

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
"health.steps.goal", "lineWidth": 10 }` with both keys in `dataBindings`. Last night's sleep as a
number: `{ "type": "number", "value": "health.sleep.asleep", "format": "duration" }`; a full sleep
app is `docs/examples/sleep.miniapp.json` in the repository.

The full contract is `docs/miniapp.schema.json` and `docs/miniapp-format.md` in the
`hrudek/orbit` repository.
