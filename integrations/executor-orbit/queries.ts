// Queries (revision 2.5), as Orbit's MiniAppQueries: the sources, their fields and how query.* keys read.
import type { Type } from "./expression.js";

type Kind = "number" | "text" | "date";
type Source = { fields: Record<string, Kind>; limit: number; patterns: string[] };
export type Query = Record<string, unknown>;

/** One entry per `source`; its parameters are in docs/miniapp.schema.json ($defs.<source>Query). */
export const sources: Record<string, Source> = {
  calendar: {
    fields: { title: "text", start: "date", end: "date", allDay: "number", days: "number", location: "text", calendar: "text", color: "text", match1: "text" },
    limit: 8,
    patterns: ["titleMatches", "titleExcludes"],
  },
};

export const sourceOf = (query: unknown): Source | undefined => {
  const name = (query as Query | null)?.source;
  return typeof name === "string" && Object.hasOwn(sources, name) ? sources[name] : undefined;
};

export const limitOf = (query: Query): number => (typeof query.limit === "number" ? query.limit : sourceOf(query)!.limit);

/** What is wrong with a query's regular expressions; JavaScript's syntax with the u flag stands in for ICU's. */
export function patternIssues(name: string, query: unknown): { path: string; message: string }[] {
  const source = sourceOf(query);
  if (!source) return [];
  return source.patterns.flatMap((param) => {
    const pattern = (query as Query)[param];
    if (typeof pattern !== "string" || !pattern) return [];
    try {
      new RegExp(pattern, "iu");
      return [];
    } catch {
      return [{ path: `queries.${name}.${param}`, message: "is not a valid regular expression" }];
    }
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

/** The plain words of a pattern's first capture group, such as Früh and Spät from ^(Früh|Spät|[A-Z]{2}), for sample matches. */
function groupWords(pattern: unknown): string[] {
  if (typeof pattern !== "string") return [];
  const group = /\((?!\?)([^()]*)/.exec(pattern)?.[1] ?? "";
  return group.split("|").filter((word) => /^[\p{L}\d ]+$/u.test(word));
}

/** Plausible rows for a query, as the preview's sample data: every slot up to the limit filled. */
export function querySamples(name: string, query: unknown, now: string): Record<string, string | number> {
  const source = sourceOf(query);
  if (!source) return {};
  const values: Record<string, string | number> = {};
  const limit = limitOf(query as Query);
  values[`query.${name}.count`] = limit;
  values[`query.${name}.total`] = limit + 2;
  const { titleMatches, allDay, calendars } = query as Query;
  const words = groupWords(titleMatches);
  const day = new Date(now);
  day.setUTCHours(0, 0, 0, 0);
  for (let slot = 1; slot <= limit; slot++) {
    const offset = Math.floor((slot - 1) / 2), late = (slot - 1) % 2 === 1;
    const whole = allDay === "only";
    const start = new Date(day.getTime() + offset * 86_400_000 + (whole ? 0 : (late ? 14 : 6) * 3_600_000));
    const end = new Date(start.getTime() + (whole ? 86_400_000 : 7.5 * 3_600_000));
    const word = words.length ? words[(slot - 1) % words.length] : titleMatches ? "Früh" : undefined;
    const row: Record<string, string | number> = {
      title: word ?? sampleTitles[(slot - 1) % sampleTitles.length],
      start: start.toISOString(), end: end.toISOString(), allDay: whole ? 1 : 0, days: offset,
      calendar: Array.isArray(calendars) && typeof calendars[0] === "string" ? calendars[0] : "Kalender", color: "#34C759",
    };
    if (word && titleMatches) row.match1 = word;
    if (!word && slot % 3 === 2) row.location = "Praxis Dr. Berg";
    for (const [field, value] of Object.entries(row)) values[`query.${name}.${slot}.${field}`] = value;
  }
  return values;
}
