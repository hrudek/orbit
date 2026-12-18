// Queries (revision 2.5), as Orbit's MiniAppQueries: the sources, their fields and how query.* keys read.
import type { Type } from "./expression.js";

type Kind = "number" | "text" | "date";
type Source = { fields: Record<string, Kind>; limit: number };
export type Query = Record<string, unknown>;

/** One entry per `source`; its parameters are in docs/miniapp.schema.json ($defs.<source>Query). */
export const sources: Record<string, Source> = {
  calendar: {
    fields: { title: "text", start: "date", end: "date", allDay: "number", days: "number", location: "text", calendar: "text", color: "text", matched: "text" },
    limit: 8,
  },
};

export const sourceOf = (query: unknown): Source | undefined => {
  const name = (query as Query | null)?.source;
  return typeof name === "string" && Object.hasOwn(sources, name) ? sources[name] : undefined;
};

export const limitOf = (query: Query): number => (typeof query.limit === "number" ? query.limit : sourceOf(query)!.limit);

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

const shape = (key: string) =>
  `unknown data key "${key}"; a query reads as query.<name>.count, query.<name>.total or query.<name>.<n>.<field>`;

/** The type of a query.* key and what is wrong with it, as MiniAppQueries.kind(of:in:). */
export function queryType(key: string, queries: Record<string, unknown>): { type: Type; kind?: Kind; issue?: string } {
  const parts = key.split(".");
  if (parts.length < 3 || parts[0] !== "query") return { type: "any", issue: shape(key) };
  const [, name, slot, field] = parts;
  if (!Object.hasOwn(queries, name)) return { type: "any", issue: `query "${name}" is not declared in queries` };
  if (parts.length === 3 && (slot === "count" || slot === "total")) return { type: "number", kind: "number" };
  if (parts.length !== 4 || !/^[1-9][0-9]*$/.test(slot)) return { type: "any", issue: shape(key) };
  const query = queries[name] as Query;
  const source = sourceOf(query);
  if (!source) return { type: "any" };
  const limit = limitOf(query);
  if (Number(slot) > limit) return { type: "any", issue: `"${key}": query "${name}" has slots 1 to ${limit} (its limit)` };
  if (!Object.hasOwn(source.fields, field)) {
    return { type: "any", issue: `"${key}": ${query.source} queries have no field "${field}"; use one of ${Object.keys(source.fields).sort().join(", ")}` };
  }
  const kind = source.fields[field];
  return { type: kind, kind };
}

/** The kind of a query field, for sample data; field names keep one kind across sources. */
export function fieldKind(key: string): Kind | undefined {
  const parts = key.split(".");
  if (parts[0] !== "query") return undefined;
  if (parts.length === 3) return parts[2] === "count" || parts[2] === "total" ? "number" : undefined;
  return parts.length === 4 ? Object.values(sources).find((source) => Object.hasOwn(source.fields, parts[3]))?.fields[parts[3]] : undefined;
}

const sampleTitles = ["Team-Meeting", "Zahnarzt", "Sport", "Elternabend", "Abendessen mit Anna", "Friseur", "Yoga", "Projekt-Review"];

/** Plausible rows for a query, as the preview's sample data: every slot up to the limit filled. */
export function querySamples(name: string, query: unknown, now: string): Record<string, string | number> {
  const source = sourceOf(query);
  if (!source) return {};
  const values: Record<string, string | number> = {};
  const limit = limitOf(query as Query);
  values[`query.${name}.count`] = limit;
  values[`query.${name}.total`] = limit + 2;
  const { allDay, calendars } = query as Query;
  const words = [
    ...(Array.isArray((query as Query).titleStartsWith) ? ((query as Query).titleStartsWith as string[]) : []),
    ...(Array.isArray((query as Query).titleContains) ? ((query as Query).titleContains as string[]) : []),
  ];
  const day = new Date(now);
  day.setUTCHours(0, 0, 0, 0);
  for (let slot = 1; slot <= limit; slot++) {
    const offset = Math.floor((slot - 1) / 2), late = (slot - 1) % 2 === 1;
    const whole = allDay === "only";
    const start = new Date(day.getTime() + offset * 86_400_000 + (whole ? 0 : (late ? 14 : 6) * 3_600_000));
    const end = new Date(start.getTime() + (whole ? 86_400_000 : 7.5 * 3_600_000));
    const word = words.length ? words[(slot - 1) % words.length] : undefined;
    const row: Record<string, string | number> = {
      title: word ?? sampleTitles[(slot - 1) % sampleTitles.length],
      start: start.toISOString(), end: end.toISOString(), allDay: whole ? 1 : 0, days: offset,
      calendar: Array.isArray(calendars) && typeof calendars[0] === "string" ? calendars[0] : "Kalender", color: "#34C759",
    };
    const { matched } = titleMatch(String(row.title), query as Query);
    if (matched !== undefined) row.matched = matched;
    if (!word && slot % 3 === 2) row.location = "Praxis Dr. Berg";
    for (const [field, value] of Object.entries(row)) values[`query.${name}.${slot}.${field}`] = value;
  }
  return values;
}
