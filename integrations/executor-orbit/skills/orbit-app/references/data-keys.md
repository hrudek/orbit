Part of the `orbit-app` skill: the data keys for `dataBindings`, templates and `orbit.data.get`. SKILL.md has the manifest and the widgets.

## Data keys

<!-- data-keys:begin -->
<!-- Generated from docs/data-bindings.json by scripts/generate-bindings.mjs. Do not edit. -->
Values are stored in a fixed unit; `{key:unit}` shows a number in its key's display in the
device's region, `{key:duration}` shows seconds as hours and minutes.

| Display | |
|---|---|
| `count` | Whole number: 6,843 |
| `decimal` | One fraction digit: 23.4 |
| `percent` | A fraction as percent: 0.97 → 97% |
| `duration` | Seconds as hours and minutes: 7 hr, 32 min |
| `distance` | Meters as km, or mi where the region uses miles: 4.2 km |
| `height` | Meters as m, or feet and inches: 1.80 m |
| `length` | Meters as cm or m, or inches: 74 cm |
| `weight` | Kilograms as kg, or lb in the US: 72.5 kg |
| `energy` | Kilocalories: 420 kcal |
| `temperature` | Degrees Celsius as °C, or °F in the US: 36.6 °C |
| `speed` | Meters per second as km/h, or mph where the region uses miles: 5.2 km/h |
| `water` | Milliliters as ml or l, or fl oz in the US: 1.5 l |
| `swimDistance` | Meters as m, or yd in the US: 1,500 m |
| `depth` | Meters as m, or ft in the US: 12.5 m |
| `symbol` | The number with the unit symbol given for the key: 62 /min |

### Date and time (German: Datum und Uhrzeit)

| Key | Kind | Display | |
|---|---|---|---|
| `date.now` | date | – | The time the view is drawn (the widget entry's date). |

### Steps (German: Schritte)

Today's steps from HealthKit and, while the app is open, the motion coprocessor.

| Key | Kind | Display | |
|---|---|---|---|
| `health.steps.today` | number | count | Steps since midnight (HealthKit, CoreMotion while the app is open). Reads 0 after midnight until new data arrives. |
| `health.steps.goal` | number | count | Daily step goal (10 000). |
| `health.steps.progress` | number | percent | `today / goal`, for `percent`. Reads 0 after midnight until new data arrives. |
| `health.steps.updated` | date | – | When the step count was last updated. |

### Sleep (German: Schlaf)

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

### Workouts (German: Trainings)

| Key | Kind | Display | |
|---|---|---|---|
| `health.workout.last.type` | text | – | Activity of the latest workout, e.g. `Running`. |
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

### Activity rings (German: Aktivitätsringe)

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

### Profile (German: Profil)

What the owner entered in the Health profile.

| Key | Kind | Display | |
|---|---|---|---|
| `health.characteristic.dateOfBirth` | date | – | Date of birth. |
| `health.characteristic.age` | number | count | Age in years. |
| `health.characteristic.biologicalSex` | text | – | `female`, `male` or `other`. |
| `health.characteristic.bloodType` | text | – | Blood type, e.g. `A+`. |
| `health.characteristic.fitzpatrickSkinType` | text | – | Skin type `I` to `VI`. |
| `health.characteristic.wheelchairUse` | text | – | `yes` or `no`. |
| `health.characteristic.activityMoveMode` | text | – | `Active energy` or `Move time`. |

### Emotions and mood (German: Gefühle und Stimmung)

State of mind entries from the Health app's mood log (momentary emotions and daily moods). Valence runs from -1 (very unpleasant) to 1 (very pleasant).

| Key | Kind | Display | |
|---|---|---|---|
| `health.stateOfMind.latest.valence` | number | decimal | Valence of the latest entry, -1 to 1. |
| `health.stateOfMind.latest.feeling` | text | – | The latest entry's valence in words: `very unpleasant` to `very pleasant`. |
| `health.stateOfMind.latest.kind` | text | – | `Emotion` (a momentary emotion) or `Daily mood` (a daily mood). |
| `health.stateOfMind.latest.labels` | text | – | The latest entry's labels, e.g. `Calm, Grateful`; missing without labels. |
| `health.stateOfMind.latest.associations` | text | – | What the latest entry relates to, e.g. `Work, Family`; missing without any. |
| `health.stateOfMind.latest.date` | date | – | When the latest entry was logged. |
| `health.stateOfMind.count7d` | number | count | Entries in the 7 days before today. |
| `health.stateOfMind.valenceAvg7d` | number | decimal | Average valence of the entries in the 7 days before today. |

### Mental health questionnaires (German: Fragebögen zur psychischen Gesundheit)

The latest anxiety (GAD-7) and depression (PHQ-9) questionnaires from the Health app.

| Key | Kind | Display | |
|---|---|---|---|
| `health.gad7.score` | number | count | Score of the latest GAD-7 questionnaire, 0 to 21. |
| `health.gad7.risk` | text | – | Its anxiety risk: `minimal`, `mild`, `moderate` or `severe`. |
| `health.gad7.date` | date | – | When it was filled in. |
| `health.phq9.score` | number | count | Score of the latest PHQ-9 questionnaire, 0 to 27. |
| `health.phq9.risk` | text | – | Its depression risk: `minimal`, `mild`, `moderate`, `moderately severe` or `severe`. |
| `health.phq9.date` | date | – | When it was filled in. |

### ECG (German: EKG)

Electrocardiograms recorded with the ECG app on Apple Watch.

| Key | Kind | Display | |
|---|---|---|---|
| `health.ecg.latest.classification` | text | – | Result of the latest ECG, e.g. `Sinus rhythm`, `Atrial fibrillation` or `Inconclusive: high heart rate`. |
| `health.ecg.latest.averageHeartRate` | number | symbol | Average heart rate during the latest ECG. |
| `health.ecg.latest.symptoms` | text | – | `symptoms` or `no symptoms`, as entered after the latest ECG; missing when nothing was entered. |
| `health.ecg.latest.date` | date | – | When the latest ECG was recorded. |
| `health.ecg.count7d` | number | count | ECGs in the 7 days before today. |

### Hearing tests and heartbeat series (German: Hörtests und Herzschlagreihen)

Audiograms and beat-to-beat heartbeat series have no single value to show; these keys say when the latest was recorded.

| Key | Kind | Display | |
|---|---|---|---|
| `health.audiogram.latestDate` | date | – | When the latest hearing test (audiogram) was taken. |
| `health.heartbeatSeries.latestDate` | date | – | When the latest heartbeat series was recorded (Apple Watch records them with HRV and irregular-rhythm checks). |

### Medications (German: Medikamente)

Medications from the Health app and their logged doses. iOS shares them only after the separate step “Allow Medications & Vision”, where the owner picks each medication; until then and for unshared medications these keys are missing. HealthKit does not share schedules, so there is no next-dose key.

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

### Vision prescriptions (German: Sehhilfen)

Glasses and contact lens prescriptions from the Health app. iOS shares them only after the step “Allow Medications & Vision”, where the owner picks each prescription.

| Key | Kind | Display | |
|---|---|---|---|
| `health.visionPrescription.latest.type` | text | – | `Glasses` or `Contact lenses`. |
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

### Shifts (German: Schichten)

Work shifts among the events of all calendars in the next 14 days, read with EventKit once calendar access is allowed; widgets read the calendar themselves. A shift is an event whose title starts with the word `Früh`, `Spät`, `Nacht` or `Bereitschaft` (any case; `Frühstück` is none) or with a code of 2–4 capital letters and digits, at least one of each, followed by a time (`S3P 17:00 - 0:30 Uhr`). All-day events count too.

| Key | Kind | Display | |
|---|---|---|---|
| `shift.next.kind` | text | – | The next shift that has not ended (a running one included): its kind as written, e.g. `Früh` or `S3P`. |
| `shift.next.title` | text | – | Its full title. |
| `shift.next.start` | date | – | Its start, from the event, not the title. |
| `shift.next.end` | date | – | Its end. |
| `shift.next.days` | number | count | Calendar days from today to its start day; 0 is today or a running shift. |
| `shift.next.calendar` | text | – | The name of its calendar. |
| `shift.next2.kind` | text | – | The second shift that has not ended (a running one included): its kind as written, e.g. `Früh` or `S3P`. |
| `shift.next2.title` | text | – | Its full title. |
| `shift.next2.start` | date | – | Its start, from the event, not the title. |
| `shift.next2.end` | date | – | Its end. |
| `shift.next2.days` | number | count | Calendar days from today to its start day; 0 is today or a running shift. |
| `shift.next2.calendar` | text | – | The name of its calendar. |
| `shift.next3.kind` | text | – | The third shift that has not ended (a running one included): its kind as written, e.g. `Früh` or `S3P`. |
| `shift.next3.title` | text | – | Its full title. |
| `shift.next3.start` | date | – | Its start, from the event, not the title. |
| `shift.next3.end` | date | – | Its end. |
| `shift.next3.days` | number | count | Calendar days from today to its start day; 0 is today or a running shift. |
| `shift.next3.calendar` | text | – | The name of its calendar. |
| `shift.day1.kind` | text | – | The kind of the first shift starting today; missing without one. |
| `shift.day2.kind` | text | – | The kind of the first shift starting tomorrow; missing without one. |
| `shift.day3.kind` | text | – | The kind of the first shift starting today + 2 days; missing without one. |
| `shift.day4.kind` | text | – | The kind of the first shift starting today + 3 days; missing without one. |
| `shift.day5.kind` | text | – | The kind of the first shift starting today + 4 days; missing without one. |
| `shift.day6.kind` | text | – | The kind of the first shift starting today + 5 days; missing without one. |
| `shift.day7.kind` | text | – | The kind of the first shift starting today + 6 days; missing without one. |
| `shift.count7d` | number | count | Shifts starting in the next 7 days, today included. |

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

A 2-day Open-Meteo forecast for the last known location (rounded to about 1 km), fetched at most every 30 minutes by the app or a widget. Daily values follow the forecast location’s local day. Temperatures round to whole degrees with ties toward positive infinity (`6.5` → `7`, `-6.5` → `-6`). `unit` converts to °F in the US before rounding. Use `decimal` for tenths of a degree Celsius. `weather.hour1` starts with the current hour. Orbit inserts upcoming sunrise and sunset within the available hours in time order and keeps the first six columns (`weather.hour1` … `weather.hour6`). Conditions are in German for German locales and English otherwise. Orbit icons are `weather.clear-day`, `weather.clear-night`, `weather.partly-day`, `weather.partly-night`, `weather.cloud`, `weather.fog`, `weather.drizzle`, `weather.rain`, `weather.snow`, `weather.storm`, `weather.sunrise` and `weather.sunset`.

| Key | Kind | Display | |
|---|---|---|---|
| `weather.temperature` | number | temperature | Temperature this hour. |
| `weather.condition` | text | – | The current condition, e.g. `Mostly sunny` or `Meist sonnig`. |
| `weather.symbol` | text (SF Symbol) | – | An SF Symbol name for the condition (night variants at night). |
| `weather.icon` | text (icon) | – | The current Orbit icon name. |
| `weather.code` | number | count | The WMO weather code. |
| `weather.high` | number | temperature | Today's high. |
| `weather.low` | number | temperature | Today's low. |
| `weather.precipitation` | number | percent | Today's highest chance of precipitation. |
| `weather.sunrise` | date | – | Today's sunrise. |
| `weather.sunset` | date | – | Today's sunset. |
| `weather.hour1.time` | text | – | Current hour without leading zeros: `6 Uhr` in German, `6` in other 24-hour locales, `4 PM` in 12-hour ones. |
| `weather.hour1.temperature` | number | temperature | Its temperature (for a sunrise or sunset column, that hour's). |
| `weather.hour1.symbol` | text (SF Symbol) | – | Its SF Symbol name (night variants at night, `sunrise.fill` or `sunset.fill`). |
| `weather.hour1.icon` | text (icon) | – | Its Orbit icon name. |
| `weather.hour1.condition` | text | – | Its localized condition or sun event. |
| `weather.hour1.precipitation` | number | percent | Its chance of precipitation. |
| `weather.hour2.time` | text | – | Column 2 time, e.g. `16 Uhr` in German, `16` in other 24-hour locales, `4 PM` in 12-hour ones. Sun events include minutes without `Uhr`, e.g. `16:25` or `4:25 PM`. |
| `weather.hour2.temperature` | number | temperature | Its temperature (for a sunrise or sunset column, that hour's). |
| `weather.hour2.symbol` | text (SF Symbol) | – | Its SF Symbol name (night variants at night, `sunrise.fill` or `sunset.fill`). |
| `weather.hour2.icon` | text (icon) | – | Its Orbit icon name. |
| `weather.hour2.condition` | text | – | Its localized condition or sun event. |
| `weather.hour2.precipitation` | number | percent | Its chance of precipitation. |
| `weather.hour3.time` | text | – | Column 3 time, e.g. `16 Uhr` in German, `16` in other 24-hour locales, `4 PM` in 12-hour ones. Sun events include minutes without `Uhr`, e.g. `16:25` or `4:25 PM`. |
| `weather.hour3.temperature` | number | temperature | Its temperature (for a sunrise or sunset column, that hour's). |
| `weather.hour3.symbol` | text (SF Symbol) | – | Its SF Symbol name (night variants at night, `sunrise.fill` or `sunset.fill`). |
| `weather.hour3.icon` | text (icon) | – | Its Orbit icon name. |
| `weather.hour3.condition` | text | – | Its localized condition or sun event. |
| `weather.hour3.precipitation` | number | percent | Its chance of precipitation. |
| `weather.hour4.time` | text | – | Column 4 time, e.g. `16 Uhr` in German, `16` in other 24-hour locales, `4 PM` in 12-hour ones. Sun events include minutes without `Uhr`, e.g. `16:25` or `4:25 PM`. |
| `weather.hour4.temperature` | number | temperature | Its temperature (for a sunrise or sunset column, that hour's). |
| `weather.hour4.symbol` | text (SF Symbol) | – | Its SF Symbol name (night variants at night, `sunrise.fill` or `sunset.fill`). |
| `weather.hour4.icon` | text (icon) | – | Its Orbit icon name. |
| `weather.hour4.condition` | text | – | Its localized condition or sun event. |
| `weather.hour4.precipitation` | number | percent | Its chance of precipitation. |
| `weather.hour5.time` | text | – | Column 5 time, e.g. `16 Uhr` in German, `16` in other 24-hour locales, `4 PM` in 12-hour ones. Sun events include minutes without `Uhr`, e.g. `16:25` or `4:25 PM`. |
| `weather.hour5.temperature` | number | temperature | Its temperature (for a sunrise or sunset column, that hour's). |
| `weather.hour5.symbol` | text (SF Symbol) | – | Its SF Symbol name (night variants at night, `sunrise.fill` or `sunset.fill`). |
| `weather.hour5.icon` | text (icon) | – | Its Orbit icon name. |
| `weather.hour5.condition` | text | – | Its localized condition or sun event. |
| `weather.hour5.precipitation` | number | percent | Its chance of precipitation. |
| `weather.hour6.time` | text | – | Column 6 time, e.g. `16 Uhr` in German, `16` in other 24-hour locales, `4 PM` in 12-hour ones. Sun events include minutes without `Uhr`, e.g. `16:25` or `4:25 PM`. |
| `weather.hour6.temperature` | number | temperature | Its temperature (for a sunrise or sunset column, that hour's). |
| `weather.hour6.symbol` | text (SF Symbol) | – | Its SF Symbol name (night variants at night, `sunrise.fill` or `sunset.fill`). |
| `weather.hour6.icon` | text (icon) | – | Its Orbit icon name. |
| `weather.hour6.condition` | text | – | Its localized condition or sun event. |
| `weather.hour6.precipitation` | number | percent | Its chance of precipitation. |
| `weather.updated` | date | – | When the forecast was fetched. |

### Motion

Core Motion's activity detection while the app is open.

| Key | Kind | Display | |
|---|---|---|---|
| `motion.activity` | text | – | The current activity: `Still`, `Walking`, `Running`, `Cycling`, `Driving` or `Unknown`. Missing 30 minutes after the app last saw it. |
| `motion.activity.symbol` | text (SF Symbol) | – | An SF Symbol name for it. |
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
| `latestValue` | text | The latest entry's value in words, e.g. `mild` or `Perimenopause`; only types with value texts below have it. |

**Activity**

| Type | | Aggregation | Display |
|---|---|---|---|
| `stepCount` | Steps (German: Schritte) | cumulative | count |
| `distanceWalkingRunning` | Walking and running distance (German: Gehen und Laufen (Strecke)) | cumulative | distance |
| `distanceCycling` | Cycling distance (German: Radfahren (Strecke)) | cumulative | distance |
| `distanceWheelchair` | Wheelchair distance (German: Rollstuhl (Strecke)) | cumulative | distance |
| `distanceSwimming` | Swimming distance (German: Schwimmen (Strecke)) | cumulative | swimDistance |
| `distanceDownhillSnowSports` | Downhill snow sports distance (German: Wintersport (Strecke)) | cumulative | distance |
| `distanceRowing` | Rowing distance (German: Rudern (Strecke)) | cumulative | distance |
| `distancePaddleSports` | Paddle sports distance (German: Paddeln (Strecke)) | cumulative | distance |
| `distanceCrossCountrySkiing` | Cross-country skiing distance (German: Skilanglauf (Strecke)) | cumulative | distance |
| `distanceSkatingSports` | Skating distance (German: Eislaufen (Strecke)) | cumulative | distance |
| `flightsClimbed` | Flights climbed (German: Etagen) | cumulative | count |
| `nikeFuel` | NikeFuel | cumulative | count |
| `pushCount` | Wheelchair pushes (German: Rollstuhlschübe) | cumulative | count |
| `swimmingStrokeCount` | Swimming strokes (German: Schwimmzüge) | cumulative | count |
| `activeEnergyBurned` | Active energy (German: Aktivenergie) | cumulative | energy |
| `basalEnergyBurned` | Resting energy (German: Ruheenergie) | cumulative | energy |
| `appleExerciseTime` | Exercise minutes (German: Trainingszeit) | cumulative | duration |
| `appleMoveTime` | Move minutes (German: Bewegungszeit) | cumulative | duration |
| `appleStandTime` | Stand minutes (German: Stehzeit) | cumulative | duration |
| `timeInDaylight` | Time in daylight (German: Zeit im Tageslicht) | cumulative | duration |
| `vo2Max` | Cardio fitness (VO₂ max) (German: Cardiofitness (VO₂max)) | discrete | symbol (ml/(kg·min)) |
| `walkingSpeed` | Walking speed (German: Gehgeschwindigkeit) | discrete | speed |
| `walkingStepLength` | Walking step length (German: Schrittlänge) | discrete | length |
| `walkingAsymmetryPercentage` | Walking asymmetry (German: Gangasymmetrie) | discrete | percent |
| `walkingDoubleSupportPercentage` | Double support time (German: Doppelstandphase) | discrete | percent |
| `appleWalkingSteadiness` | Walking steadiness (German: Gehsicherheit) | discrete | percent |
| `sixMinuteWalkTestDistance` | Six-minute walk (German: Sechs-Minuten-Gehtest) | discrete | distance |
| `stairAscentSpeed` | Stair speed: up (German: Treppensteigen (aufwärts)) | discrete | speed |
| `stairDescentSpeed` | Stair speed: down (German: Treppensteigen (abwärts)) | discrete | speed |
| `runningSpeed` | Running speed (German: Laufgeschwindigkeit) | discrete | speed |
| `runningStrideLength` | Running stride length (German: Schrittlänge beim Laufen) | discrete | length |
| `runningPower` | Running power (German: Laufleistung) | discrete | symbol (W) |
| `runningGroundContactTime` | Ground contact time (German: Bodenkontaktzeit) | discrete | symbol (ms) |
| `runningVerticalOscillation` | Vertical oscillation (German: Vertikale Bewegung beim Laufen) | discrete | length |
| `cyclingSpeed` | Cycling speed (German: Radgeschwindigkeit) | discrete | speed |
| `cyclingPower` | Cycling power (German: Radleistung) | discrete | symbol (W) |
| `cyclingFunctionalThresholdPower` | Functional threshold power (German: Funktionelle Schwellenleistung) | discrete | symbol (W) |
| `cyclingCadence` | Cycling cadence (German: Trittfrequenz) | discrete | symbol (/min) |
| `crossCountrySkiingSpeed` | Cross-country skiing speed (German: Skilanglauf (Tempo)) | discrete | speed |
| `paddleSportsSpeed` | Paddle sports speed (German: Paddeln (Tempo)) | discrete | speed |
| `rowingSpeed` | Rowing speed (German: Rudern (Tempo)) | discrete | speed |
| `physicalEffort` | Physical effort (German: Körperliche Anstrengung) | discrete | symbol (kcal/(kg·h)) |
| `workoutEffortScore` | Workout effort (German: Trainingsanstrengung) | discrete | decimal |
| `estimatedWorkoutEffortScore` | Estimated workout effort (German: Geschätzte Trainingsanstrengung) | discrete | decimal |
| `underwaterDepth` | Underwater depth (German: Tauchtiefe) | discrete | depth |
| `waterTemperature` | Water temperature (German: Wassertemperatur) | discrete | temperature |

**Body measurements**

| Type | | Aggregation | Display |
|---|---|---|---|
| `height` | Height (German: Größe) | discrete | height |
| `bodyMass` | Weight (German: Gewicht) | discrete | weight |
| `bodyMassIndex` | Body mass index (German: Body-Mass-Index) | discrete | decimal |
| `leanBodyMass` | Lean body mass (German: Fettfreie Körpermasse) | discrete | weight |
| `bodyFatPercentage` | Body fat percentage (German: Körperfettanteil) | discrete | percent |
| `waistCircumference` | Waist circumference (German: Taillenumfang) | discrete | length |
| `bodyTemperature` | Body temperature (German: Körpertemperatur) | discrete | temperature |
| `basalBodyTemperature` | Basal body temperature (German: Basaltemperatur) | discrete | temperature |
| `appleSleepingWristTemperature` | Sleeping wrist temperature (German: Handgelenktemperatur im Schlaf) | discrete | temperature |

**Heart and vitals**

| Type | | Aggregation | Display |
|---|---|---|---|
| `heartRate` | Heart rate (German: Herzfrequenz) | discrete | symbol (/min) |
| `restingHeartRate` | Resting heart rate (German: Ruhepuls) | discrete | symbol (/min) |
| `walkingHeartRateAverage` | Walking heart rate average (German: Gehpuls) | discrete | symbol (/min) |
| `heartRateVariabilitySDNN` | Heart rate variability (German: Herzfrequenzvariabilität) | discrete | symbol (ms) |
| `heartRateVariabilityRMSSD` | Heart rate variability (RMSSD) (German: Herzfrequenzvariabilität (RMSSD)) | discrete | symbol (ms) |
| `heartRateRecoveryOneMinute` | Cardio recovery (German: Herzfrequenzerholung) | discrete | symbol (/min) |
| `atrialFibrillationBurden` | AFib history (German: Vorhofflimmern-Anteil) | discrete | percent |
| `oxygenSaturation` | Blood oxygen (German: Blutsauerstoff) | discrete | percent |
| `respiratoryRate` | Respiratory rate (German: Atemfrequenz) | discrete | symbol (/min) |
| `bloodPressureSystolic` | Blood pressure (systolic) (German: Blutdruck (systolisch)) | discrete | symbol (mmHg) |
| `bloodPressureDiastolic` | Blood pressure (diastolic) (German: Blutdruck (diastolisch)) | discrete | symbol (mmHg) |
| `bloodGlucose` | Blood glucose (German: Blutzucker) | discrete | symbol (mg/dl) |
| `insulinDelivery` | Insulin delivery (German: Insulin) | cumulative | symbol (IE) |
| `bloodAlcoholContent` | Blood alcohol content (German: Blutalkohol) | discrete | percent |
| `numberOfAlcoholicBeverages` | Alcoholic drinks (German: Alkoholische Getränke) | cumulative | count |
| `electrodermalActivity` | Electrodermal activity (German: Elektrodermale Aktivität) | discrete | symbol (µS) |
| `forcedExpiratoryVolume1` | Forced expiratory volume (FEV1) (German: Einsekundenkapazität (FEV1)) | discrete | symbol (l) |
| `forcedVitalCapacity` | Forced vital capacity (German: Forcierte Vitalkapazität) | discrete | symbol (l) |
| `peakExpiratoryFlowRate` | Peak expiratory flow (German: Peak-Flow) | discrete | symbol (l/min) |
| `inhalerUsage` | Inhaler usage (German: Inhalator-Anwendungen) | cumulative | count |
| `numberOfTimesFallen` | Falls (German: Stürze) | cumulative | count |
| `peripheralPerfusionIndex` | Perfusion index (German: Perfusionsindex) | discrete | percent |
| `appleSleepingBreathingDisturbances` | Breathing disturbances (German: Atemstörungen im Schlaf) | discrete | decimal |
| `environmentalAudioExposure` | Environmental sound levels (German: Umgebungslautstärke) | discrete | symbol (dB) |
| `headphoneAudioExposure` | Headphone audio levels (German: Kopfhörerlautstärke) | discrete | symbol (dB) |
| `environmentalSoundReduction` | Environmental sound reduction (German: Geräuschreduzierung) | discrete | symbol (dB) |
| `uvExposure` | UV exposure (German: UV-Belastung) | discrete | decimal |

**Nutrition**

| Type | | Aggregation | Display |
|---|---|---|---|
| `dietaryEnergyConsumed` | Dietary energy (German: Nahrungsenergie) | cumulative | energy |
| `dietaryWater` | Water (German: Wasser) | cumulative | water |
| `dietaryCaffeine` | Caffeine (German: Koffein) | cumulative | symbol (mg) |
| `dietaryProtein` | Protein | cumulative | symbol (g) |
| `dietaryCarbohydrates` | Carbohydrates (German: Kohlenhydrate) | cumulative | symbol (g) |
| `dietaryFiber` | Fiber (German: Ballaststoffe) | cumulative | symbol (g) |
| `dietarySugar` | Sugar (German: Zucker) | cumulative | symbol (g) |
| `dietaryFatTotal` | Total fat (German: Fett) | cumulative | symbol (g) |
| `dietaryFatSaturated` | Saturated fat (German: Gesättigte Fettsäuren) | cumulative | symbol (g) |
| `dietaryFatMonounsaturated` | Monounsaturated fat (German: Einfach ungesättigte Fettsäuren) | cumulative | symbol (g) |
| `dietaryFatPolyunsaturated` | Polyunsaturated fat (German: Mehrfach ungesättigte Fettsäuren) | cumulative | symbol (g) |
| `dietaryCholesterol` | Cholesterol (German: Cholesterin) | cumulative | symbol (mg) |
| `dietarySodium` | Sodium (German: Natrium) | cumulative | symbol (mg) |
| `dietaryPotassium` | Potassium (German: Kalium) | cumulative | symbol (mg) |
| `dietaryCalcium` | Calcium | cumulative | symbol (mg) |
| `dietaryIron` | Iron (German: Eisen) | cumulative | symbol (mg) |
| `dietaryMagnesium` | Magnesium | cumulative | symbol (mg) |
| `dietaryPhosphorus` | Phosphorus (German: Phosphor) | cumulative | symbol (mg) |
| `dietaryZinc` | Zinc (German: Zink) | cumulative | symbol (mg) |
| `dietaryCopper` | Copper (German: Kupfer) | cumulative | symbol (mg) |
| `dietaryManganese` | Manganese (German: Mangan) | cumulative | symbol (mg) |
| `dietaryChloride` | Chloride (German: Chlorid) | cumulative | symbol (mg) |
| `dietarySelenium` | Selenium (German: Selen) | cumulative | symbol (µg) |
| `dietaryIodine` | Iodine (German: Jod) | cumulative | symbol (µg) |
| `dietaryChromium` | Chromium (German: Chrom) | cumulative | symbol (µg) |
| `dietaryMolybdenum` | Molybdenum (German: Molybdän) | cumulative | symbol (µg) |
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
| `dietaryPantothenicAcid` | Pantothenic acid (German: Pantothensäure) | cumulative | symbol (mg) |
| `dietaryFolate` | Folate (German: Folat) | cumulative | symbol (µg) |
| `dietaryBiotin` | Biotin | cumulative | symbol (µg) |

Category types:

**Activity and mindfulness**

| Type | | Value texts |
|---|---|---|
| `appleStandHour` | Stand hours (German: Stehstunden) | `stood`, `not stood` |
| `mindfulSession` | Mindful minutes (German: Achtsamkeit) | – |
| `handwashingEvent` | Handwashing (German: Händewaschen) | – |
| `toothbrushingEvent` | Toothbrushing (German: Zähneputzen) | – |

**Notifications**

| Type | | Value texts |
|---|---|---|
| `highHeartRateEvent` | High heart rate (German: Hohe Herzfrequenz) | – |
| `lowHeartRateEvent` | Low heart rate (German: Niedrige Herzfrequenz) | – |
| `irregularHeartRhythmEvent` | Irregular rhythm (German: Unregelmäßiger Herzrhythmus) | – |
| `lowCardioFitnessEvent` | Low cardio fitness (German: Niedrige Cardiofitness) | – |
| `appleWalkingSteadinessEvent` | Walking steadiness notification (German: Gehsicherheit (Mitteilung)) | `low`, `very low`, `still low`, `still very low` |
| `environmentalAudioExposureEvent` | Loud environment (German: Laute Umgebung) | – |
| `headphoneAudioExposureEvent` | Headphone audio exposure (German: Laute Kopfhörer) | – |
| `sleepApneaEvent` | Sleep apnea (German: Atemaussetzer im Schlaf) | – |
| `hypertensionEvent` | Hypertension (German: Bluthochdruck) | – |

**Cycle tracking**

| Type | | Value texts |
|---|---|---|
| `menstrualFlow` | Menstruation | `bleeding`, `light`, `medium`, `heavy`, `none` |
| `intermenstrualBleeding` | Spotting (German: Zwischenblutung) | – |
| `infrequentMenstrualCycles` | Infrequent periods (German: Seltene Zyklen) | – |
| `irregularMenstrualCycles` | Irregular cycles (German: Unregelmäßige Zyklen) | – |
| `persistentIntermenstrualBleeding` | Persistent spotting (German: Anhaltende Zwischenblutung) | – |
| `prolongedMenstrualPeriods` | Prolonged periods (German: Verlängerte Periode) | – |
| `ovulationTestResult` | Ovulation test (German: Ovulationstest) | `negative`, `LH surge`, `indeterminate`, `Estrogen surge` |
| `pregnancyTestResult` | Pregnancy test (German: Schwangerschaftstest) | `negative`, `positive`, `indeterminate` |
| `progesteroneTestResult` | Progesterone test (German: Progesterontest) | `negative`, `positive`, `indeterminate` |
| `cervicalMucusQuality` | Cervical mucus (German: Zervixschleim) | `dry`, `sticky`, `creamy`, `watery`, `egg white` |
| `sexualActivity` | Sexual activity (German: Sexuelle Aktivität) | – |
| `contraceptive` | Contraceptives (German: Verhütung) | `unspecified`, `Implant`, `Injection`, `IUD`, `vaginal ring`, `pill`, `Patch` |
| `pregnancy` | Pregnancy (German: Schwangerschaft) | – |
| `lactation` | Lactation (German: Stillzeit) | – |
| `bleedingAfterPregnancy` | Bleeding after pregnancy (German: Blutung nach der Schwangerschaft) | `bleeding`, `light`, `medium`, `heavy`, `none` |
| `bleedingDuringPregnancy` | Bleeding during pregnancy (German: Blutung in der Schwangerschaft) | `bleeding`, `light`, `medium`, `heavy`, `none` |
| `menopausalState` | Menopause | `Menopause`, `Perimenopause`, `none` |
| `bleedingAfterMenopause` | Bleeding after menopause (German: Blutung nach der Menopause) | `bleeding`, `light`, `medium`, `heavy`, `none` |

**Symptoms** – Entries marked as not present are not counted.

| Type | | Value texts |
|---|---|---|
| `abdominalCramps` | Abdominal cramps (German: Bauchkrämpfe) | `present`, `not present`, `mild`, `moderate`, `severe` |
| `acne` | Acne (German: Akne) | `present`, `not present`, `mild`, `moderate`, `severe` |
| `appetiteChanges` | Appetite changes (German: Appetitveränderungen) | `changed`, `no change`, `decreased`, `increased` |
| `bladderIncontinence` | Bladder incontinence (German: Blasenschwäche) | `present`, `not present`, `mild`, `moderate`, `severe` |
| `bloating` | Bloating (German: Blähungen) | `present`, `not present`, `mild`, `moderate`, `severe` |
| `breastPain` | Breast pain (German: Brustschmerzen) | `present`, `not present`, `mild`, `moderate`, `severe` |
| `chestTightnessOrPain` | Chest tightness or pain (German: Engegefühl in der Brust) | `present`, `not present`, `mild`, `moderate`, `severe` |
| `chills` | Chills (German: Schüttelfrost) | `present`, `not present`, `mild`, `moderate`, `severe` |
| `constipation` | Constipation (German: Verstopfung) | `present`, `not present`, `mild`, `moderate`, `severe` |
| `coughing` | Coughing (German: Husten) | `present`, `not present`, `mild`, `moderate`, `severe` |
| `diarrhea` | Diarrhea (German: Durchfall) | `present`, `not present`, `mild`, `moderate`, `severe` |
| `dizziness` | Dizziness (German: Schwindel) | `present`, `not present`, `mild`, `moderate`, `severe` |
| `drySkin` | Dry skin (German: Trockene Haut) | `present`, `not present`, `mild`, `moderate`, `severe` |
| `fainting` | Fainting (German: Ohnmacht) | `present`, `not present`, `mild`, `moderate`, `severe` |
| `fatigue` | Fatigue (German: Erschöpfung) | `present`, `not present`, `mild`, `moderate`, `severe` |
| `fever` | Fever (German: Fieber) | `present`, `not present`, `mild`, `moderate`, `severe` |
| `generalizedBodyAche` | Body and muscle aches (German: Gliederschmerzen) | `present`, `not present`, `mild`, `moderate`, `severe` |
| `hairLoss` | Hair loss (German: Haarausfall) | `present`, `not present`, `mild`, `moderate`, `severe` |
| `headache` | Headache (German: Kopfschmerzen) | `present`, `not present`, `mild`, `moderate`, `severe` |
| `heartburn` | Heartburn (German: Sodbrennen) | `present`, `not present`, `mild`, `moderate`, `severe` |
| `hotFlashes` | Hot flashes (German: Hitzewallungen) | `present`, `not present`, `mild`, `moderate`, `severe` |
| `lossOfSmell` | Loss of smell (German: Geruchsverlust) | `present`, `not present`, `mild`, `moderate`, `severe` |
| `lossOfTaste` | Loss of taste (German: Geschmacksverlust) | `present`, `not present`, `mild`, `moderate`, `severe` |
| `lowerBackPain` | Lower back pain (German: Schmerzen im unteren Rücken) | `present`, `not present`, `mild`, `moderate`, `severe` |
| `memoryLapse` | Memory lapse (German: Gedächtnislücken) | `present`, `not present`, `mild`, `moderate`, `severe` |
| `moodChanges` | Mood changes (German: Stimmungsschwankungen) | `present`, `not present` |
| `nausea` | Nausea (German: Übelkeit) | `present`, `not present`, `mild`, `moderate`, `severe` |
| `nightSweats` | Night sweats (German: Nachtschweiß) | `present`, `not present`, `mild`, `moderate`, `severe` |
| `pelvicPain` | Pelvic pain (German: Beckenschmerzen) | `present`, `not present`, `mild`, `moderate`, `severe` |
| `rapidPoundingOrFlutteringHeartbeat` | Rapid, pounding or fluttering heartbeat (German: Herzrasen oder -flattern) | `present`, `not present`, `mild`, `moderate`, `severe` |
| `runnyNose` | Runny nose (German: Laufende Nase) | `present`, `not present`, `mild`, `moderate`, `severe` |
| `shortnessOfBreath` | Shortness of breath (German: Kurzatmigkeit) | `present`, `not present`, `mild`, `moderate`, `severe` |
| `sinusCongestion` | Sinus congestion (German: Verstopfte Nebenhöhlen) | `present`, `not present`, `mild`, `moderate`, `severe` |
| `skippedHeartbeat` | Skipped heartbeat (German: Herzstolpern) | `present`, `not present`, `mild`, `moderate`, `severe` |
| `sleepChanges` | Sleep changes (German: Schlafveränderungen) | `present`, `not present` |
| `soreThroat` | Sore throat (German: Halsschmerzen) | `present`, `not present`, `mild`, `moderate`, `severe` |
| `vaginalDryness` | Vaginal dryness (German: Scheidentrockenheit) | `present`, `not present`, `mild`, `moderate`, `severe` |
| `vomiting` | Vomiting (German: Erbrechen) | `present`, `not present`, `mild`, `moderate`, `severe` |
| `wheezing` | Wheezing (German: Pfeifende Atmung) | `present`, `not present`, `mild`, `moderate`, `severe` |

Not available:

- Clinical records and documents (allergies, conditions, lab results, medications from providers, immunizations, procedures, vital signs, notes, coverage, CDA documents): reading them needs the Health Records capability in Orbit's entitlements and a regenerated provisioning profile; planned for a later signing batch.
- Blood pressure and food correlations: they only group samples the keys above already read (`bloodPressureSystolic`, `bloodPressureDiastolic`, the `dietary` types).
- Workout routes: GPS tracks have no single value to show; `health.workout.last.distance` covers the distance.
- Hip circumference and the reference sex of the Health profile: new in iOS 27.3, and Orbit runs from iOS 27.0, so reading them needs availability checks in the app first.
- Verifiable health records (vaccination certificates): HealthKit hands them out only one at a time through its own sheet, not to a widget.
- Sleep analysis is not a generic category type: the `health.sleep.*` keys above cover it.
<!-- data-keys:end -->
