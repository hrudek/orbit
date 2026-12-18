Part of the `orbit-app` skill: the parameters and fields of every query source. SKILL.md has [Queries](SKILL.md#queries): how query keys and `item()` read, and the shifts example.

# Query sources

## Calendar

`"source": "calendar"` lists events from today on, sorted by day, all-day events first, then by start:

- `days` 1–60 (default 14): today and the days after it. `limit` 1–20 (default 8): rows.
- `calendars`: names, any case (default all). `allDay`: `include` (default), `exclude`, `only`.
- `titleStartsWith`, `titleContains`, `titleExcludes`: lists of 1–20 plain texts (≤ 40 characters, not
  only white space or accents), no regular expressions. Kept: the title starts with a `titleStartsWith` entry as a whole word (`Früh` matches
  "Früh 6:00" and "Früh-Dienst", not "Frühstück"), contains a `titleContains` entry, and contains no
  `titleExcludes` entry. Any case and accents (`fruh` = `Früh`).
- `startsFrom`: `now` (default; events that have not ended, a running one included) or `today` (ended
  ones of today too).

Fields: `title`, `start`, `end` (dates), `allDay` (1/0), `days` (0 today, 1 tomorrow), `location`,
`calendar`, `color` (`#RRGGBB`) and `matched`: the `titleStartsWith` entry that matched, as written, else the
`titleContains` one (`item('shifts', 1, 'matched')` is "Früh" for "Früh 6:00 - 13:30 Uhr").

## Reminders and birthdays

`"source": "reminders"` lists open reminders by due date (overdue first, undated last), then completed ones:

- `lists`: names, any case (default all). `limit` 1–20 (default 8). `minPriority`: `low`, `medium`, `high`.
- `dueWithinDays` 0–60: open ones due by the end of that day (0 today), overdue included; undated ones
  then only with `undated: "include"`. `overdue` and `undated`: `include` (default), `exclude`, `only`.
- `completed`: `exclude` (default), `include` (after the open ones), `only`; `completedWithinDays` 0–60
  (default 7) bounds them. `titleStartsWith` / `titleContains` / `titleExcludes` as for calendar queries.

Fields: `title`, `due` (date), `days` (0 today, -1 yesterday), `overdue` (1/0), `list`, `color`,
`priority` (0 none, 1 low, 2 medium, 3 high), `notes` (first line), `completed` (1/0), `completedAt`,
`matched`. `due`, `days` and `overdue` only for reminders with a due date.

`"source": "birthdays"` lists contacts' birthdays from today on, the soonest first: `days` 1–366 (default
30), `limit` 1–20 (default 8). Fields: `name`, `date`, `days` (0 today), `age` (when the birth year is known).

Reminders due by tomorrow on one list, overdue ones marked:

```json
{
  "queries": {
    "todo": { "source": "reminders", "lists": ["Einkauf"], "dueWithinDays": 1, "limit": 5 }
  },
  "widgets": {
    "systemSmall": {
      "type": "vstack", "alignment": "leading", "spacing": 6,
      "children": [
        { "type": "text", "text": "Einkauf · {query.todo.total}", "style": "headline" },
        { "type": "repeat", "count": "=query.todo.count", "direction": "vertical", "spacing": 4, "alignment": "leading", "item": {
          "type": "text", "style": "subheadline", "lineLimit": 1, "minScale": 0.7,
          "color": "=item('todo', index + 1, 'overdue') == 1 ? 'red' : 'primary'",
          "text": "{=item('todo', index + 1, 'title')}"
        } },
        { "type": "text", "text": "Alles erledigt", "style": "caption", "when": "=query.todo.count == 0" }
      ]
    }
  }
}
```

## Health, workouts and sleep

Health sources (Health permission) are cached by the app, so widgets show them while the phone is locked;
values are in the fixed units of the `health.*` keys (m, kcal, s).

- `"source": "health"`: `type` (required; a Health data by type id such as `stepCount`, `heartRate`,
  `mindfulSession`), `aggregate` (cumulative `sum`/`avg` per day; discrete `avg`/`min`/`max`/`latest`;
  categories `count`/`duration`), and `days` 1–90 (default 1: one row) or `bucket` `day`/`week` with
  `buckets` 1–31 (default 7; rows oldest first, the last today's). Fields `date`, `value`;
  `query.<name>.value` is the whole window's value.
- `"source": "workouts"`: `days` 1–90 (default 7), `activity` (`Running`, `Yoga`, any case), `limit` 1–20
  (default 5); newest first. Fields `type`, `start`, `end`, `duration`, `activeEnergy`, `distance` (use `unit`).
- `"source": "sleep"`: `nights` 1–14 (default 7), oldest first, the last ended today. Fields `date`, `asleep`,
  `inBed`, `deep`, `rem`, `core`, `awake` (seconds, 0 without sleep), `bedtime`, `wakeTime`.

Steps of the last 7 days as bars:

```json
{
  "queries": { "steps": { "source": "health", "type": "stepCount", "bucket": "day" } },
  "widgets": { "systemMedium": { "type": "hstack", "spacing": 12, "children": [
    { "type": "vstack", "alignment": "leading", "children": [
      { "type": "text", "text": "Schritte", "style": "headline" },
      { "type": "number", "value": "query.steps.value", "style": "title2" } ] },
    { "type": "repeat", "count": 7, "direction": "vertical", "spacing": 3, "item": { "type": "hstack", "spacing": 6, "children": [
      { "type": "text", "style": "caption2", "minScale": 0.6, "frame": { "width": 22 }, "text": "{=weekdayName(weekday(item('steps', index + 1, 'date')), 'short')}" },
      { "type": "progress", "value": "=item('steps', index + 1, 'value') ?? 0", "goal": 10000 } ] } }
  ] } }
}
```

Sleep of the last 7 nights as rings:

```json
{
  "queries": { "sleep": { "source": "sleep" } },
  "widgets": { "systemSmall": { "type": "vstack", "alignment": "leading", "spacing": 8, "children": [
    { "type": "text", "text": "{query.sleep.7.asleep:duration}", "style": "headline", "lineLimit": 1, "minScale": 0.5 },
    { "type": "repeat", "count": 7, "spacing": 4, "item": {
      "type": "ring", "value": "=item('sleep', index + 1, 'asleep')", "goal": 28800, "size": 14, "lineWidth": 3 } }
  ] } }
}
```
