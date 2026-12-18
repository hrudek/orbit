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

/** Escapes a pattern may use besides a backslash before punctuation: classes, word boundaries, newline and tab. */
const classEscapes = "dDwWsS";
const plainEscapes = "nt";
/** Characters with a meaning of their own: outside a class they need a backslash to stand for themselves. */
const syntax = "^$\\.*+?()[]{}|/";

/**
 * Whether a pattern stays inside the subset that ICU (which matches on the phone) and JavaScript read alike, and
 * that runs fast on a 200-character title; undefined when it does, else what is outside it. The same check as
 * QueryPattern.unsupported in Shared/MiniApp/MiniAppQueries.swift: keep the two identical.
 *
 * The subset: characters; \\d \\D \\w \\W \\s \\S \\b \\B \\n \\t and a backslash before one of ^ $ \\ . * + ? ( ) [ ] { } | /;
 * `.`, `^`, `$`; classes [...] and [^...] of characters, ranges such as a-z and those escapes (no \\b, and - also
 * escapes); groups (...), (?:...), (?=...) and (?!...); `|`; quantifiers ? * + {n} {n,} {n,m} (n, m ≤ 100), each
 * optionally lazy (?). A group repeated more than once holds no quantifier and no `|`, and the ranges of all
 * quantifiers multiplied are at most 1000, counting * + {n,} as 200, ? as 2 and {n,m} as m - n + 1: ICU backtracks
 * through every way to split a title among them, and measured on 200-character titles that stays under 50 ms.
 */
export function unsupported(pattern: string): string | undefined {
  const chars = Array.from(pattern);
  if (chars.length > 200) return "must be at most 200 characters";
  const at = (index: number): string | undefined => chars[index];
  const isDigit = (char: string | undefined) => char !== undefined && char >= "0" && char <= "9";
  /** An open group: whether it is a lookahead and holds a quantifier or `|`; the outermost entry is the pattern. */
  const groups = [{ lookahead: false, complex: false, empty: true }];
  /** The ranges of the quantifiers so far multiplied: a bound on how far ICU backtracks on one title. */
  let cost = 1;
  /** What the last item was: none at a start, a `|` or an anchor; else something a quantifier may follow. */
  let last: "none" | "atom" | "lookahead" | "group" = "none";
  let lastComplex = false;
  let index = 0;
  while (index < chars.length) {
    const char = chars[index];
    const top = groups[groups.length - 1];
    if (char === "\\") {
      const next = at(index + 1);
      if (next === undefined) return "ends in a lone \\";
      if (next === "b" || next === "B") last = "none";
      else if (classEscapes.includes(next) || plainEscapes.includes(next) || syntax.includes(next)) last = "atom";
      else return `uses \\${next}; the supported escapes are \\d \\D \\w \\W \\s \\S \\b \\B \\n \\t and \\ before ^ $ \\ . * + ? ( ) [ ] { } | /`;
      top.empty = false;
      lastComplex = false;
      index += 2;
    } else if (char === "[") {
      const end = classEnd(chars, index);
      if (typeof end === "string") return end;
      top.empty = false;
      last = "atom";
      lastComplex = false;
      index = end;
    } else if (char === "(") {
      let kind: "group" | "lookahead" = "group";
      let length = 1;
      if (at(index + 1) === "?") {
        const mark = at(index + 2);
        if (mark === ":") length = 3;
        else if (mark === "=" || mark === "!") [kind, length] = ["lookahead", 3];
        else return "uses (?" + (mark ?? "") + "; the supported groups are (...), (?:...), (?=...) and (?!...)";
      }
      groups.push({ lookahead: kind === "lookahead", complex: false, empty: true });
      last = "none";
      index += length;
    } else if (char === ")") {
      if (groups.length === 1) return "has a ) without its (";
      const group = groups.pop()!;
      if (group.empty) return "has an empty group ()";
      const parent = groups[groups.length - 1];
      parent.empty = false;
      parent.complex ||= group.complex;
      last = group.lookahead ? "lookahead" : "group";
      lastComplex = group.complex;
      index += 1;
    } else if (char === "|") {
      top.complex = true;
      last = "none";
      index += 1;
    } else if (char === "^" || char === "$") {
      top.empty = false;
      last = "none";
      index += 1;
    } else if (char === "*" || char === "+" || char === "?" || char === "{") {
      let length = 1;
      let repeats = char !== "?";
      let range = char === "?" ? 2 : 200;
      if (char === "{") {
        let end = index + 1;
        const number = () => {
          const begin = end;
          while (isDigit(at(end))) end += 1;
          return end > begin && end - begin <= 3 ? Number(chars.slice(begin, end).join("")) : undefined;
        };
        const low = number();
        let high = low;
        if (at(end) === ",") {
          end += 1;
          high = isDigit(at(end)) ? number() : undefined;
        }
        if (low === undefined || at(end) !== "}") return "has a { that is not a quantifier {n}, {n,} or {n,m}; write \\{ for the character";
        if (low > 100 || (high !== undefined && (high > 100 || high < low))) return "has a quantifier {n,m} outside 0 ≤ n ≤ m ≤ 100";
        repeats = high === undefined || high > 1;
        range = high === undefined ? 200 : high - low + 1;
        length = end - index + 1;
      }
      if (last === "none" || last === "lookahead") return "has a quantifier that does not follow a character, class or group";
      if (at(index + length) === "?") length += 1;
      if (at(index + length) === "+") return "uses a possessive quantifier such as a++, which the format does not support";
      if (last === "group" && repeats && lastComplex) {
        return "repeats a group that holds a quantifier or |, such as (a+)+ or (a|b)+, which can take seconds on a long title; write (a|b) as a class [ab]";
      }
      top.complex = true;
      if ((cost *= range) > 1000) return "has quantifiers that together can take seconds on a long title: their ranges multiplied may be at most 1000, where *, + and {n,} count 200, ? 2 and {n,m} m-n+1; write {1,20} instead of a second +";
      last = "none";
      index += length;
    } else if (char === "]" || char === "}") {
      return `has a lone ${char}; write \\${char} for the character`;
    } else {
      top.empty = false;
      last = "atom";
      lastComplex = false;
      index += 1;
    }
  }
  if (groups.length > 1) return "has a ( without its )";
  return undefined;
}

/** The index after a class that starts at `start`, or what is outside the subset in it. */
function classEnd(chars: string[], start: number): number | string {
  const message = "has a class [...] with something other than characters, ranges such as a-z and the escapes \\d \\D \\w \\W \\s \\S \\n \\t and \\ before punctuation";
  let index = start + 1;
  if (chars[index] === "^") index += 1;
  const first = index;
  let dashes = 0;
  if (chars[index] === "]") return "has an empty class [] or [^]";
  if (chars[index] === ":") return message;
  /** One member at `index`: a single character (with its code point and whether a range may not end in it) or a class escape. */
  const member = (): { length: number; point?: number; dash?: boolean } | undefined => {
    const char = chars[index];
    if (char === undefined || char === "[" || char === "]") return undefined;
    if (char === "&" && chars[index + 1] === "&") return undefined;
    if (char === "-" && ((index !== first && chars[index + 1] !== "]" && chars[index + 1] !== undefined) || dashes++ > 0)) return undefined;
    if (char !== "\\") return { length: 1, point: char.codePointAt(0), dash: char === "-" || char === "&" };
    const next = chars[index + 1];
    if (next === undefined) return undefined;
    if (classEscapes.includes(next)) return { length: 2 };
    if (next === "n") return { length: 2, point: 10 };
    if (next === "t") return { length: 2, point: 9 };
    if (syntax.includes(next) || next === "-") return { length: 2, point: next.codePointAt(0), dash: next === "-" };
    return undefined;
  };
  while (chars[index] !== "]") {
    if (chars[index] === undefined) return "has a [ without its ]";
    const low = member();
    if (!low) return message;
    index += low.length;
    if (chars[index] === "-" && chars[index + 1] !== "]" && chars[index + 1] !== undefined) {
      index += 1;
      const high = member();
      if (!high || low.point === undefined || high.point === undefined || low.dash || high.dash) return message;
      if (high.point < low.point) return "has a range such as z-a that runs backwards";
      index += high.length;
    }
  }
  return index + 1;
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
