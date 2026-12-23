Part of the `orbit-app` skill: the actions a component or the page can run. SKILL.md has [State and actions](SKILL.md#state-and-actions).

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
| `system.openURL` | **`url`**: text ≤ 2000, a link. A link starting with https:, http:, mailto:, tel:, sms:, maps:, orbit:, calshow: (Calendar at a date, see calendarURL), weather: (weather:// opens the Weather app) or x-apple-reminderkit: (one reminder, see reminderURL). Shortcuts go through system.runShortcut. | Open link |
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
