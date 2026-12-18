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

/** A quantifier at `index`: its length, whether it repeats (more than once) and whether it is unbounded. */
function quantifier(pattern: string, index: number): { length: number; repeats: boolean; unbounded: boolean } | undefined {
  let found: { length: number; repeats: boolean; unbounded: boolean } | undefined;
  const char = pattern[index];
  if (char === "*" || char === "+") found = { length: 1, repeats: true, unbounded: true };
  else if (char === "?") found = { length: 1, repeats: false, unbounded: false };
  else if (char === "{") {
    const match = /^\{(\d+)(,(\d*))?\}/.exec(pattern.slice(index));
    if (!match) return undefined;
    const unbounded = match[2] !== undefined && match[3] === "";
    const high = match[2] === undefined ? Number(match[1]) : Number(match[3]);
    found = { length: match[0].length, repeats: unbounded || high > 1, unbounded };
  } else return undefined;
  if (pattern[index + found.length] === "?" || pattern[index + found.length] === "+") found.length += 1;
  return found;
}

/**
 * What ICU, which matches patterns on the phone, reads differently, refuses or can take seconds on, though
 * JavaScript accepts it: the same check as QueryPattern.unsupported in Shared/MiniApp/MiniAppQueries.swift.
 */
export function unsupported(pattern: string): string | undefined {
  const groups = [{ lookbehind: false, quantified: false, unbounded: false }];
  let index = 0;
  while (index < pattern.length) {
    const char = pattern[index];
    const top = groups[groups.length - 1];
    if (char === "\\") {
      if (pattern.startsWith("u{", index + 1)) return "uses \\u{…}, which the phone does not read; write the character itself";
      index += 2;
    } else if (char === "[") {
      let end = index + 1;
      if (pattern[end] === "^") end += 1;
      if (pattern[end] === "]") return "uses [] or [^], which the phone reads differently";
      while (end < pattern.length && pattern[end] !== "]") end += pattern[end] === "\\" ? 2 : 1;
      index = end + 1;
    } else if (char === "(") {
      groups.push({ lookbehind: pattern.startsWith("(?<=", index) || pattern.startsWith("(?<!", index), quantified: false, unbounded: false });
      index += 1;
    } else if (char === ")" && groups.length > 1) {
      const group = groups.pop()!;
      if (group.lookbehind && group.unbounded) return "a lookbehind needs a bounded length: no +, * or {n,} inside it";
      index += 1;
      const repeated = quantifier(pattern, index);
      if (repeated?.repeats && group.quantified) return "repeats a group that holds a quantifier, such as (a+)+, which can take seconds on a long title";
      const parent = groups[groups.length - 1];
      parent.quantified ||= group.quantified || repeated !== undefined;
      parent.unbounded ||= group.unbounded || repeated?.unbounded === true;
      index += repeated?.length ?? 0;
    } else {
      const found = index > 0 && pattern[index - 1] !== "(" ? quantifier(pattern, index) : undefined;
      if (found) {
        top.quantified = true;
        top.unbounded ||= found.unbounded;
        index += found.length;
      } else index += 1;
    }
  }
  return undefined;
}

/** What is wrong with a query's regular expressions: what ICU lacks, then JavaScript's own syntax check. */
export function patternIssues(name: string, query: unknown): { path: string; message: string }[] {
  const source = sourceOf(query);
  if (!source) return [];
  return source.patterns.flatMap((param) => {
    const pattern = (query as Query)[param];
    if (typeof pattern !== "string" || !pattern) return [];
    const path = `queries.${name}.${param}`;
    const problem = unsupported(pattern);
    if (problem) return [{ path, message: problem }];
    try {
      new RegExp(pattern, "iu");
      return [];
    } catch {
      return [{ path, message: "is not a valid regular expression" }];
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
