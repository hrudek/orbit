// Queries (revision 2.5), as Orbit's MiniAppQueries: the sources, their fields and how query.* keys read.
import catalog from "./preview/catalog.json" with { type: "json" };
import type { Type } from "./expression.js";

type Kind = "number" | "text" | "date";
type Row = Record<string, string | number>;
type Problem = { param: string; message: string };
type Found = { kind?: Kind; issue?: string };
type Source = {
  fields: Record<string, Kind>;
  /** A row field's kind (none: known once the rows are read) or what is wrong with it; default: `fields`. */
  field?: (query: Query, field: string) => Found;
  /** query.<name>.<value> not in `summary`; without it a source has none. */
  value?: (query: Query, value: string) => Found;
  /** Values of the whole query, query.<name>.<field>. */
  summary?: Record<string, Kind>;
  /** What `unit` shows a field as, as MiniAppQueries.fieldDisplays. */
  displays?: Record<string, string>;
  limit: (query: Query) => number;
  /** What the schema cannot check, as the source's init(params:) in Swift reports it. */
  issues?: (query: Query) => Problem[];
  /** Plausible rows for the preview's sample data, `limit` of them; `filled`: the slots the preview's data fills. */
  samples: (query: Query, now: string, limit: number, filled: number) => { rows: Row[]; total: number; summary?: Row };
};
export type Query = Record<string, unknown>;

const numberOr = (value: unknown, fallback: number) => (typeof value === "number" ? value : fallback);
const bindings: Record<string, { kind: string }> = catalog.bindings;
const samples: Record<string, unknown> = catalog.samples;
const dayMs = 86_400_000;
const startOfDay = (now: string) => {
  const day = new Date(now);
  day.setUTCHours(0, 0, 0, 0);
  return day;
};
const iso = (time: number) => new Date(time).toISOString();

/** A Health type's kind, as its health.<type>.* keys in docs/data-bindings.json show it. */
function healthKind(type: unknown): "cumulative" | "discrete" | "category" | undefined {
  if (typeof type !== "string") return undefined;
  const has = (suffix: string) => Object.hasOwn(bindings, `health.${type}.${suffix}`);
  return has("sum7d") ? "cumulative" : has("latestDate") && has("min7d") ? "discrete" : has("countToday") ? "category" : undefined;
}
const aggregates = { cumulative: ["sum", "avg"], discrete: ["avg", "min", "max", "latest"], category: ["count", "duration"] };
const kindNames = { cumulative: "a cumulative quantity", discrete: "a discrete quantity", category: "a category" };
const aggregateOf = (query: Query) => (typeof query.aggregate === "string" ? query.aggregate : aggregates[healthKind(query.type) ?? "cumulative"][0]);

/** Workout activity names as health.workout.lastType gives them, by their lowercased form. */
const activities = new Map(catalog.workoutActivities.map((name) => [name.toLowerCase(), name]));

/** One entry per `source`; its parameters are in docs/miniapp.schema.json ($defs.<source>Query). */
export const sources: Record<string, Source> = {
  calendar: {
    fields: { title: "text", start: "date", end: "date", allDay: "number", days: "number", location: "text", calendar: "text", color: "text", matched: "text" },
    limit: (query) => numberOr(query.limit, 8),
    issues: titleIssues,
    samples: calendarSamples,
  },
  health: {
    fields: { date: "date", value: "number" },
    summary: { value: "number" },
    limit: (query) => (query.bucket === undefined ? 1 : numberOr(query.buckets, 7)),
    issues: (query) => {
      const problems: Problem[] = [];
      const kind = healthKind(query.type);
      if (typeof query.type === "string" && !kind) {
        problems.push({ param: "type", message: "must be a quantity or category type id from docs/data-bindings.json, such as stepCount or heartRate" });
      }
      if (kind && typeof query.aggregate === "string" && !aggregates[kind].includes(query.aggregate)) {
        problems.push({ param: "aggregate", message: `${query.type} is ${kindNames[kind]}; use one of ${aggregates[kind].join(", ")}` });
      }
      if (query.bucket !== undefined && query.days !== undefined) problems.push({ param: "days", message: "a bucketed query covers its buckets; leave out days" });
      if (query.bucket === undefined && query.buckets !== undefined) problems.push({ param: "buckets", message: "needs bucket (day or week)" });
      return problems;
    },
    samples: healthSamples,
  },
  workouts: {
    fields: { type: "text", start: "date", end: "date", duration: "number", activeEnergy: "number", distance: "number" },
    displays: { duration: "duration", activeEnergy: "energy", distance: "distance" },
    limit: (query) => numberOr(query.limit, 5),
    issues: (query) =>
      typeof query.activity === "string" && !activities.has(query.activity.toLowerCase())
        ? [{ param: "activity", message: `"${query.activity}" is not a workout activity; use a name such as Running, Cycling or Yoga` }]
        : [],
    samples: workoutSamples,
  },
  sleep: {
    fields: { date: "date", asleep: "number", inBed: "number", deep: "number", rem: "number", core: "number", awake: "number", bedtime: "date", wakeTime: "date" },
    displays: { asleep: "duration", inBed: "duration", deep: "duration", rem: "duration", core: "duration", awake: "duration" },
    limit: (query) => numberOr(query.nights, 7),
    samples: sleepSamples,
  },
  reminders: {
    fields: {
      title: "text", due: "date", days: "number", overdue: "number", list: "text", color: "text", priority: "number",
      notes: "text", completed: "number", completedAt: "date", matched: "text",
      id: "text", location: "text",
    },
    limit: (query) => numberOr(query.limit, 8),
    issues: titleIssues,
    samples: bySlot(reminderSample),
  },
  birthdays: {
    fields: { name: "text", date: "date", days: "number", age: "number" },
    limit: (query) => numberOr(query.limit, 8),
    samples: bySlot(birthdaySample),
  },
  executor: {
    fields: {},
    field: executorField,
    summary: { updated: "date", error: "text" },
    value: (query, value) =>
      query.rows !== undefined ? { issue: "a query with rows has only count, total, updated and error besides its rows" } : executorField(query, value),
    limit: (query) => numberOr(query.limit, 10),
    issues: ({ path, input, fields }) => [
      ...(typeof path === "string" && /^tools(\.executor\.|\["executor"\])/.test(path) ? [{ param: "path", message: "cannot call Executor's own tools (tools.executor.*)" }] : []),
      ...(input && new TextEncoder().encode(JSON.stringify(input)).length > 4096 ? [{ param: "input", message: "must be at most 4096 bytes as JSON" }] : []),
      ...Object.keys(fields && typeof fields === "object" ? fields : {}).filter((field) => ["count", "total", "updated", "error"].includes(field))
        .map((field) => ({ param: "fields", message: `"${field}" is not a field name: not count, total, updated or error` })),
    ],
    samples: executorSamples,
  },
};

const fieldName = /^[a-z][A-Za-z0-9]{0,31}$/;
function executorField(query: Query, field: string): Found {
  const fields = query.fields;
  if (fields && typeof fields === "object") {
    return Object.hasOwn(fields, field) ? {} : { issue: `this query's fields are ${Object.keys(fields).sort().join(", ")}` };
  }
  return fieldName.test(field) ? {} : { issue: `"${field}" is not a field name: letters and digits, starting with a small letter` };
}

/** The kind Orbit gives an executor result's value, as ExecutorQuery.dataValue: docs/fixtures/executor-dates.json checks the dates on both sides. */
export function inferKind(value: unknown): Kind {
  if (typeof value === "number") return "number";
  return typeof value === "string" && /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d+)?(Z|[+-]\d{2}:\d{2})$/.test(value) && Number.isFinite(Date.parse(value))
    ? "date" : "text";
}

export const sourceOf = (query: unknown): Source | undefined => {
  const name = (query as Query | null)?.source;
  return typeof name === "string" && Object.hasOwn(sources, name) ? sources[name] : undefined;
};

export const limitOf = (query: Query): number => sourceOf(query)!.limit(query);

/** What is wrong with a query beyond its schema, as its source's init(params:) in Swift reports it. */
export function queryIssues(name: string, query: unknown): { path: string; message: string }[] {
  return (sourceOf(query)?.issues?.(query as Query) ?? []).map(({ param, message }) => ({ path: `queries.${name}.${param}`, message }));
}

/**
 * A title or filter entry folded for comparison: lowercased, decomposed (NFD), without combining marks (\p{M}), final
 * sigma ς read as σ, as code points. The same as QueryText in Shared/MiniApp/MiniAppQueries.swift; the shared cases
 * in docs/fixtures/title-filters.json check both.
 */
export const fold = (text: string): string[] =>
  Array.from(text.toLowerCase().normalize("NFD").replace(/\p{M}/gu, "").replace(/\u03C2/g, "\u03C3"));

const isLetterOrDigit = (char: string | undefined) => char !== undefined && /[\p{L}\p{N}]/u.test(char);
const startsAt = (title: string[], entry: string[], at: number) => entry.every((char, index) => title[at + index] === char);

/** Whether the title, without leading white space, starts with the entry followed by its end or a non-letter, non-digit. */
export function startsWith(title: string[], entry: string[]): boolean {
  let start = 0;
  while (start < title.length && /\p{White_Space}/u.test(title[start])) start += 1;
  return start + entry.length <= title.length && startsAt(title, entry, start) && !isLetterOrDigit(title[start + entry.length]);
}

export function contains(title: string[], entry: string[]): boolean {
  for (let at = 0; at + entry.length <= title.length; at++) if (startsAt(title, entry, at)) return true;
  return false;
}

/** As CalendarQuery.match: whether a title passes the filters, and the entry (as written) it matched. */
export function titleMatch(title: string, query: Query): { passes: boolean; matched?: string } {
  const folded = fold(title);
  const list = (param: string) => (Array.isArray(query[param]) ? (query[param] as string[]) : undefined);
  const [starts, contained, excludes] = [list("titleStartsWith"), list("titleContains"), list("titleExcludes")];
  const start = starts?.find((entry) => startsWith(folded, fold(entry)));
  const inside = contained?.find((entry) => contains(folded, fold(entry)));
  if ((starts && start === undefined) || (contained && inside === undefined)) return { passes: false };
  if (excludes?.some((entry) => contains(folded, fold(entry)))) return { passes: false };
  return { passes: true, matched: start ?? inside };
}

const titleParams = ["titleStartsWith", "titleContains", "titleExcludes"];

/** Title filter entries that fold to nothing or only white space, as QueryParams.titleEntries rejects them. */
function titleIssues(query: Query): Problem[] {
  return titleParams.flatMap((param) => {
    const entries = query[param];
    if (!Array.isArray(entries)) return [];
    const empty = entries.some((entry) => typeof entry === "string" && fold(entry).every((char) => /\p{White_Space}/u.test(char)));
    return empty ? [{ param, message: "must hold texts with more than white space and accents" }] : [];
  });
}

const shape = (key: string) =>
  `unknown data key "${key}"; a query reads as query.<name>.count, query.<name>.total or query.<name>.<n>.<field>`;

/** The type of a query.* key and what is wrong with it, as MiniAppQueries.kind(of:in:). */
export function queryType(key: string, queries: Record<string, unknown>): { type: Type; kind?: Kind; issue?: string } {
  const parts = key.split(".");
  if (parts.length < 3 || parts[0] !== "query") return { type: "any", issue: shape(key) };
  const [, name, slot, field] = parts;
  if (!Object.hasOwn(queries, name)) return { type: "any", issue: `query "${name}" is not declared in queries` };
  if (parts.length === 3 && (slot === "count" || slot === "total")) return { type: "number", kind: "number" };
  const summary = sourceOf(queries[name])?.summary;
  if (parts.length === 3 && summary && Object.hasOwn(summary, slot)) return { type: summary[slot], kind: summary[slot] };
  if (parts.length === 3 && !/^[+-]?\d+$/.test(slot)) {
    const source = sourceOf(queries[name]);
    if (!source) return { type: "any" };
    if (!source.value) return { type: "any", issue: shape(key) };
    return found(key, source.value(queries[name] as Query, slot));
  }
  if (parts.length !== 4 || !/^[1-9][0-9]*$/.test(slot)) return { type: "any", issue: shape(key) };
  const query = queries[name] as Query;
  const source = sourceOf(query);
  if (!source) return { type: "any" };
  const limit = limitOf(query);
  if (Number(slot) > limit) return { type: "any", issue: `"${key}": query "${name}" has slots 1 to ${limit} (its limit)` };
  if (source.field) return found(key, source.field(query, field));
  if (!Object.hasOwn(source.fields, field)) {
    return { type: "any", issue: `"${key}": ${query.source} queries have no field "${field}"; use one of ${Object.keys(source.fields).sort().join(", ")}` };
  }
  const kind = source.fields[field];
  return { type: kind, kind };
}

const found = (key: string, { kind, issue }: Found): { type: Type; kind?: Kind; issue?: string } =>
  issue ? { type: "any", issue: `"${key}": ${issue}` } : { type: kind ?? "any", kind };

/** The kind of a query field, for sample data; field names keep one kind across sources. */
export function fieldKind(key: string): Kind | undefined {
  const parts = key.split(".");
  if (parts[0] !== "query") return undefined;
  if (parts.length === 3) {
    if (parts[2] === "count" || parts[2] === "total") return "number";
    return Object.values(sources).find((source) => source.summary && Object.hasOwn(source.summary, parts[2]))?.summary?.[parts[2]];
  }
  return parts.length === 4 ? Object.values(sources).find((source) => Object.hasOwn(source.fields, parts[3]))?.fields[parts[3]] : undefined;
}

/** How `unit` shows a query value, as DataContext.format(key:as:) with MiniAppQueries.display(of:). */
export function queryUnit(key: string): { kind: string; display: string } | undefined {
  const parts = key.split(".");
  if (parts.length !== 4 || parts[0] !== "query") return undefined;
  const display = Object.values(sources).find((source) => source.displays && Object.hasOwn(source.displays, parts[3]))?.displays?.[parts[3]];
  return display === undefined ? undefined : { kind: "number", display };
}

const sampleTitles = ["Team-Meeting", "Zahnarzt", "Sport", "Elternabend", "Abendessen mit Anna", "Friseur", "Yoga", "Projekt-Review"];

function calendarSamples(query: Query, now: string, limit: number) {
  const { allDay, calendars } = query;
  const words = [
    ...(Array.isArray(query.titleStartsWith) ? (query.titleStartsWith as string[]) : []),
    ...(Array.isArray(query.titleContains) ? (query.titleContains as string[]) : []),
  ];
  const day = startOfDay(now);
  const rows: Row[] = [];
  for (let slot = 1; slot <= limit; slot++) {
    const offset = Math.floor((slot - 1) / 2), late = (slot - 1) % 2 === 1;
    const whole = allDay === "only";
    const start = new Date(day.getTime() + offset * dayMs + (whole ? 0 : (late ? 14 : 6) * 3_600_000));
    const end = new Date(start.getTime() + (whole ? dayMs : 7.5 * 3_600_000));
    const word = words.length ? words[(slot - 1) % words.length] : undefined;
    const row: Row = {
      title: word ?? sampleTitles[(slot - 1) % sampleTitles.length],
      start: start.toISOString(), end: end.toISOString(), allDay: whole ? 1 : 0, days: offset,
      calendar: Array.isArray(calendars) && typeof calendars[0] === "string" ? calendars[0] : "Kalender", color: "#34C759",
    };
    const { matched } = titleMatch(String(row.title), query);
    if (matched !== undefined) row.matched = matched;
    if (!word && slot % 3 === 2) row.location = "Praxis Dr. Berg";
    rows.push(row);
  }
  return { rows, total: limit + 2 };
}

const wobble = [0.8, 1.1, 0.95, 1.25, 0.7, 1.05, 0.9];

function healthSamples(query: Query, now: string, limit: number) {
  const kind = healthKind(query.type) ?? "cumulative";
  const aggregate = aggregateOf(query);
  const sample = (suffix: string) => samples[`health.${query.type}.${suffix}`];
  const base = kind === "category" ? (aggregate === "duration" ? 900 : 2) : numberOr(sample(kind === "cumulative" ? "today" : "latest"), 100);
  const day = startOfDay(now).getTime();
  const week = query.bucket === "week", monday = day - ((new Date(day).getUTCDay() + 6) % 7) * dayMs;
  const days = week ? 7 : query.bucket === undefined ? numberOr(query.days, 1) : 1;
  const scale = kind !== "discrete" && aggregate !== "avg" ? days : 1;
  const rows: Row[] = [];
  for (let slot = 1; slot <= limit; slot++) {
    const back = limit - slot;
    const date = query.bucket === undefined ? day - (numberOr(query.days, 1) - 1) * dayMs : week ? monday - back * 7 * dayMs : day - back * dayMs;
    const value = base * scale * wobble[(slot - 1) % wobble.length];
    rows.push({ date: iso(date), value: kind === "category" && aggregate === "count" ? Math.round(value) : Math.round(value * 10) / 10 });
  }
  const values = rows.map((row) => row.value as number);
  const total = values.reduce((sum, value) => sum + value, 0);
  const whole = aggregate === "min" ? Math.min(...values) : aggregate === "max" ? Math.max(...values) : aggregate === "latest" ? values[values.length - 1]
    : aggregate === "avg" ? Math.round((total / values.length) * 10) / 10 : total;
  return { rows, total: limit, summary: { value: whole } };
}

function workoutSamples(query: Query, now: string, limit: number) {
  const activity = typeof query.activity === "string" ? activities.get(query.activity.toLowerCase()) : undefined;
  const names = activity ? [activity] : ["Running", "Cycling", "Yoga"];
  const day = startOfDay(now).getTime();
  const rows: Row[] = [];
  for (let slot = 1; slot <= limit; slot++) {
    const type = names[(slot - 1) % names.length];
    const start = day - (slot - 1) * dayMs + 7 * 3_600_000, duration = 2_700 * wobble[(slot - 1) % wobble.length];
    const row: Row = { type, start: iso(start), end: iso(start + duration * 1000), duration: Math.round(duration), activeEnergy: Math.round(duration * 0.15) };
    if (type !== "Yoga") row.distance = Math.round(duration * (type === "Cycling" ? 7 : 3));
    rows.push(row);
  }
  return { rows, total: limit + 1 };
}

function sleepSamples(_query: Query, now: string, limit: number) {
  const day = startOfDay(now).getTime();
  const rows: Row[] = [];
  for (let slot = 1; slot <= limit; slot++) {
    const date = day - (limit - slot) * dayMs;
    const asleep = Math.round(7 * 3_600 * wobble[(slot - 1) % wobble.length] / 60) * 60, awake = 900;
    const bedtime = date - 3_600_000, deep = 3_600, rem = 5_400;
    rows.push({
      date: iso(date), asleep, inBed: asleep + awake, deep, rem, core: asleep - deep - rem, awake,
      bedtime: iso(bedtime), wakeTime: iso(bedtime + (asleep + awake) * 1000),
    });
  }
  return { rows, total: limit };
}

/** Rows of a source that makes each row on its own: `sample` gives row `slot` (from 1), `day` is the start of today. */
function bySlot(sample: (query: Query, slot: number, day: Date) => Row) {
  return (query: Query, now: string, limit: number) => ({
    rows: Array.from({ length: limit }, (_, index) => sample(query, index + 1, startOfDay(now))),
    total: limit + 2,
  });
}

/** The titleStartsWith and titleContains entries, as sample titles that pass the filters. */
const titleWords = (query: Query): string[] =>
  ["titleStartsWith", "titleContains"].flatMap((param) => (Array.isArray(query[param]) ? (query[param] as string[]) : []));

const firstName = (names: unknown): string | undefined => (Array.isArray(names) && typeof names[0] === "string" ? names[0] : undefined);

function withMatched(row: Row, query: Query): Row {
  const { matched } = titleMatch(String(row.title), query);
  if (matched !== undefined) row.matched = matched;
  return row;
}

const sampleReminders = ["Milch kaufen", "Steuererklärung", "Paket abholen", "Oma anrufen", "Rechnung zahlen", "Blumen gießen", "Auto waschen", "Geschenk besorgen"];

function reminderSample(query: Query, slot: number, day: Date): Row {
  const { lists, completed, undated, overdue } = query;
  const words = titleWords(query);
  const row: Row = {
    title: words.length ? words[(slot - 1) % words.length] : sampleReminders[(slot - 1) % sampleReminders.length],
    id: `00000000-0000-4000-8000-${String(slot).padStart(12, "0")}`,
    list: firstName(lists) ?? "Erinnerungen", color: "#FF9500", priority: slot === 1 ? 3 : 0, completed: completed === "only" ? 1 : 0,
  };
  if (slot % 2 === 1) row.location = "Marktplatz 5";
  if (slot % 3 === 1) row.notes = "2 Liter, laktosefrei";
  if (completed === "only") {
    row.completedAt = new Date(day.getTime() - (slot - 1) * dayMs + 9 * 3_600_000).toISOString();
  } else if (undated !== "only") {
    const days = overdue === "only" ? -slot : overdue === "exclude" ? slot - 1 : slot - 2;
    Object.assign(row, { due: new Date(day.getTime() + days * dayMs + 9 * 3_600_000).toISOString(), days, overdue: days < 0 ? 1 : 0 });
  }
  return withMatched(row, query);
}

const sampleNames = ["Anna Berger", "Jonas Keller", "Mia Wolf", "Paul Richter", "Lea Hoffmann", "Ben Schäfer", "Emma Koch", "Noah Bauer"];

function birthdaySample(query: Query, slot: number, day: Date): Row {
  const days = (slot - 1) * 3;
  return { name: sampleNames[(slot - 1) % sampleNames.length], date: new Date(day.getTime() + days * dayMs).toISOString(), days, age: 30 + slot * 4 };
}

/**
 * Sample values for an executor query: its `fields` as "<field> <n>" in every slot up to the limit, or as many empty
 * slots as the preview's data fills when it has no fields; the real values come from that data.
 */
function executorSamples(query: Query, now: string, limit: number, filled: number) {
  const fields = query.fields && typeof query.fields === "object" ? Object.keys(query.fields) : [];
  const rows: Row[] = Array.from({ length: fields.length ? limit : filled }, (_, index) =>
    Object.fromEntries(fields.map((field) => [field, `${field} ${index + 1}`])));
  return { rows, total: rows.length, summary: { updated: now } };
}

/** Plausible rows for a query, as the preview's sample data: every slot up to the limit filled. */
export function querySamples(name: string, query: unknown, now: string, data: Record<string, unknown> = {}): Record<string, string | number> {
  const source = sourceOf(query);
  if (!source) return {};
  const limit = limitOf(query as Query);
  const filled = Math.max(0, ...Object.keys(data).map((key) => key.split("."))
    .filter((parts) => parts.length === 4 && parts[0] === "query" && parts[1] === name).map((parts) => Number(parts[2]))
    .filter((slot) => Number.isInteger(slot) && slot >= 1 && slot <= limit));
  const { rows, total, summary } = source.samples(query as Query, now, limit, filled);
  const values: Record<string, string | number> = { [`query.${name}.count`]: rows.length, [`query.${name}.total`]: total };
  for (const [field, value] of Object.entries(summary ?? {})) values[`query.${name}.${field}`] = value;
  rows.forEach((row, index) => {
    for (const [field, value] of Object.entries(row)) values[`query.${name}.${index + 1}.${field}`] = value;
  });
  return values;
}
