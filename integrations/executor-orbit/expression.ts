// Orbit expressions (format revision 2.5). Shared/MiniApp/MiniAppExpression.swift implements the same language;
// docs/fixtures/expressions.json keeps the two in step.
import { manifestSchema } from "./schema.js";

export type DateValue = { date: number };
export type Value = number | string | boolean | DateValue;
export type Type = "number" | "text" | "bool" | "date" | "any";

const limits = { length: 500, depth: 32, magnitude: 1e15 };
export const formats: ReadonlySet<string> = new Set(manifestSchema.$defs.format.enum);
const styles = ["long", "short", "narrow"];

export type Expr =
  | { kind: "literal"; value: Value }
  | { kind: "name"; name: string }
  | { kind: "unary"; op: "-" | "not"; operand: Expr }
  | { kind: "binary"; op: string; left: Expr; right: Expr }
  | { kind: "conditional"; test: Expr; then: Expr; otherwise: Expr }
  | { kind: "call"; name: string; args: Expr[] };

type Signature = { args: Type[]; optional: number; variadic?: boolean; returns: Type };
const n: Type = "number", d: Type = "date", t: Type = "text", a: Type = "any";
const dateParts = ["day", "month", "year", "weekday", "week", "weekYear", "dayOfYear", "daysInYear", "daysInMonth", "hour", "minute"];
const functions: Record<string, Signature> = Object.assign(Object.create(null) as Record<string, Signature>, {
  min: { args: [n], optional: 0, variadic: true, returns: n },
  max: { args: [n], optional: 0, variadic: true, returns: n },
  abs: { args: [n], optional: 0, returns: n },
  floor: { args: [n], optional: 0, returns: n },
  ceil: { args: [n], optional: 0, returns: n },
  round: { args: [n, n], optional: 1, returns: n },
  clamp: { args: [n, n, n], optional: 0, returns: n },
  ...Object.fromEntries(dateParts.map((name) => [name, { args: [d], optional: 1, returns: n }])),
  today: { args: [], optional: 0, returns: d },
  date: { args: [n, n, n], optional: 0, returns: d },
  nextDate: { args: [n, n], optional: 0, returns: d },
  daysUntil: { args: [d], optional: 0, returns: n },
  daysBetween: { args: [d, d], optional: 0, returns: n },
  addDays: { args: [d, n], optional: 0, returns: d },
  calendarURL: { args: [d], optional: 0, returns: t },
  reminderURL: { args: [t], optional: 0, returns: t },
  weekdayName: { args: [n, t], optional: 1, returns: t },
  monthName: { args: [n, t], optional: 1, returns: t },
  format: { args: [a, t], optional: 0, returns: t },
  text: { args: [a], optional: 0, returns: t },
  pad: { args: [n, n], optional: 0, returns: t },
  has: { args: [t], optional: 0, returns: "bool" },
  item: { args: [t, n, t], optional: 0, returns: a },
});

/** The key `item(query, slot, field)` reads (revision 2.5). */
export const itemKey = (query: string, slot: number, field: string) => `query.${query}.${slot}.${field}`;

const colorNames: ReadonlySet<string> = new Set(manifestSchema.$defs.color.oneOf[0].enum);
/** Whether the text is a color name or #RRGGBB, as a computed color must be. */
export const isColor = (text: string) => colorNames.has(text) || /^#[0-9A-Fa-f]{6}$/.test(text);
/** A computed color's value: a color name, #RRGGBB in capitals, or undefined for the default color. */
export const colorValue = (value: Value | undefined) =>
  typeof value === "string" && isColor(value) ? (value.startsWith("#") ? value.toUpperCase() : value) : undefined;

export class ExpressionError extends Error {
  constructor(message: string, readonly at: number) {
    super(message);
  }
}

type Token = { kind: "number" | "text" | "name" | "symbol" | "end"; text: string; value?: number | string; at: number };
const symbols = ["??", "==", "!=", "<=", ">=", "&&", "||", "+", "-", "*", "/", "%", "(", ")", ",", "?", ":", "<", ">", "!", "}"];
const isDigit = (c: string) => c >= "0" && c <= "9";
const isNameStart = (c: string) => (c >= "a" && c <= "z") || (c >= "A" && c <= "Z") || c === "_";
const isNamePart = (c: string) => isNameStart(c) || isDigit(c);

class Lexer {
  index: number;
  /** No token may start past it, so a long template stops at the length limit instead of parsing on. */
  private readonly limit: number;
  constructor(readonly source: string, start: number) {
    this.index = start;
    this.limit = start + limits.length;
  }

  next(): Token {
    const s = this.source;
    while (this.index < s.length && (s[this.index] === " " || s[this.index] === "\t" || s[this.index] === "\n")) this.index++;
    const at = this.index;
    if (at >= s.length) return { kind: "end", text: "", at };
    if (at > this.limit) throw new ExpressionError(`longer than ${limits.length} characters`, this.limit - limits.length);
    const c = s[at];
    if (isDigit(c)) {
      let end = at;
      while (end < s.length && isDigit(s[end])) end++;
      if (s[end] === "." && isDigit(s[end + 1] ?? "")) {
        end++;
        while (end < s.length && isDigit(s[end])) end++;
      }
      const value = Number(s.slice(at, end));
      if (value >= limits.magnitude) throw new ExpressionError("number too large", at);
      this.index = end;
      return { kind: "number", text: s.slice(at, end), value, at };
    }
    if (c === '"' || c === "'") {
      let value = "";
      let end = at + 1;
      while (end < s.length && s[end] !== c) {
        if (s[end] === "\\" && end + 1 < s.length) end++;
        value += s[end];
        end++;
      }
      if (end >= s.length) throw new ExpressionError("unclosed text: add the closing quote", at);
      this.index = end + 1;
      return { kind: "text", text: s.slice(at, end + 1), value, at };
    }
    if (isNameStart(c)) {
      let end = at;
      while (end < s.length && isNamePart(s[end])) end++;
      while (s[end] === "." && isNamePart(s[end + 1] ?? "")) {
        end++;
        while (end < s.length && isNamePart(s[end])) end++;
      }
      this.index = end;
      return { kind: "name", text: s.slice(at, end), at };
    }
    for (const symbol of symbols) {
      if (s.startsWith(symbol, at)) {
        this.index = at + symbol.length;
        return { kind: "symbol", text: symbol, at };
      }
    }
    if (c === "=") throw new ExpressionError("use == to compare", at);
    throw new ExpressionError(`unexpected character "${c}"`, at);
  }
}

const comparisons = new Set(["==", "!=", "<", "<=", ">", ">="]);
const reserved = new Set(["and", "or", "not", "true", "false"]);

class Parser {
  token: Token;
  private lexer: Lexer;
  private nesting = 0;

  constructor(source: string, start: number) {
    this.lexer = new Lexer(source, start);
    this.token = this.lexer.next();
  }

  private advance() {
    const token = this.token;
    this.token = this.lexer.next();
    return token;
  }

  private is(text: string) {
    return (this.token.kind === "symbol" || this.token.kind === "name") && this.token.text === text;
  }

  private nested<T>(parse: () => T): T {
    if (++this.nesting > limits.depth) throw new ExpressionError(`nests deeper than ${limits.depth} levels`, this.token.at);
    const result = parse();
    this.nesting--;
    return result;
  }

  expression(): Expr {
    return this.nested(() => {
      const test = this.coalesce();
      if (!this.is("?")) return test;
      this.advance();
      const then = this.expression();
      if (!this.is(":")) throw new ExpressionError('expected ":" of "condition ? then : else"', this.token.at);
      this.advance();
      return { kind: "conditional", test, then, otherwise: this.expression() };
    });
  }

  private binary(operators: string[], operand: () => Expr, op: (text: string) => string = (text) => text): Expr {
    let left = operand();
    while (operators.some((operator) => this.is(operator))) {
      const text = op(this.advance().text);
      left = { kind: "binary", op: text, left, right: operand() };
    }
    return left;
  }

  private coalesce(): Expr {
    return this.binary(["??"], () => this.or());
  }

  private or(): Expr {
    return this.binary(["or", "||"], () => this.and(), () => "or");
  }

  private and(): Expr {
    return this.binary(["and", "&&"], () => this.not(), () => "and");
  }

  private not(): Expr {
    if (this.is("not") || this.is("!")) {
      this.advance();
      return this.nested(() => ({ kind: "unary", op: "not", operand: this.not() }));
    }
    return this.comparison();
  }

  private comparison(): Expr {
    const left = this.additive();
    if (this.token.kind !== "symbol" || !comparisons.has(this.token.text)) return left;
    const op = this.advance().text;
    const right = this.additive();
    if (this.token.kind === "symbol" && comparisons.has(this.token.text)) {
      throw new ExpressionError("comparisons do not chain; join them with and", this.token.at);
    }
    return { kind: "binary", op, left, right };
  }

  private additive(): Expr {
    return this.binary(["+", "-"], () => this.multiplicative());
  }

  private multiplicative(): Expr {
    return this.binary(["*", "/", "%"], () => this.unary());
  }

  private unary(): Expr {
    if (this.is("-")) {
      this.advance();
      return this.nested(() => ({ kind: "unary", op: "-", operand: this.unary() }));
    }
    return this.primary();
  }

  private primary(): Expr {
    const token = this.advance();
    if (token.kind === "number") return { kind: "literal", value: token.value as number };
    if (token.kind === "text") return { kind: "literal", value: token.value as string };
    if (token.kind === "name") {
      if (token.text === "true" || token.text === "false") return { kind: "literal", value: token.text === "true" };
      if (reserved.has(token.text)) throw new ExpressionError(`"${token.text}" needs a value before it`, token.at);
      if (!this.is("(")) return { kind: "name", name: token.text };
      const signature = Object.hasOwn(functions, token.text) ? functions[token.text] : undefined;
      if (!signature) throw new ExpressionError(`unknown function "${token.text}"`, token.at);
      this.advance();
      const args: Expr[] = [];
      if (!this.is(")")) {
        args.push(this.expression());
        while (this.is(",")) {
          this.advance();
          args.push(this.expression());
        }
      }
      if (!this.is(")")) throw new ExpressionError('expected "," or ")"', this.token.at);
      this.advance();
      const most = signature.variadic ? Infinity : signature.args.length;
      const least = signature.args.length - signature.optional;
      if (args.length < least || args.length > most) {
        const count = least === most ? `${least}` : most === Infinity ? `at least ${least}` : `${least} or ${most}`;
        throw new ExpressionError(`${token.text}() takes ${count} argument${count === "1" ? "" : "s"}`, token.at);
      }
      const [first] = args;
      if (token.text === "has" && (first.kind !== "literal" || typeof first.value !== "string" || first.value === "")) {
        throw new ExpressionError('has() takes a data key in quotes, such as has("health.steps.today")', token.at);
      }
      const literal = (arg: Expr) => arg.kind === "literal" && typeof arg.value === "string" && arg.value !== "";
      if (token.text === "item" && !(literal(first) && literal(args[2]))) {
        throw new ExpressionError('item() takes a query name and a field in quotes, such as item("shifts", index + 1, "title")', token.at);
      }
      return { kind: "call", name: token.text, args };
    }
    if (token.text === "(") {
      const inner = this.expression();
      if (!this.is(")")) throw new ExpressionError('expected ")"', this.token.at);
      this.advance();
      return inner;
    }
    if (token.kind === "end") throw new ExpressionError("expected a value", token.at);
    throw new ExpressionError(`unexpected "${token.text}"`, token.at);
  }
}

function height(expr: Expr): number {
  switch (expr.kind) {
    case "literal": case "name": return 1;
    case "unary": return 1 + height(expr.operand);
    case "binary": return 1 + Math.max(height(expr.left), height(expr.right));
    case "conditional": return 1 + Math.max(height(expr.test), height(expr.then), height(expr.otherwise));
    case "call": return 1 + Math.max(0, ...expr.args.map(height));
  }
}

function finish(expr: Expr, length: number, at: number): Expr {
  if (length > limits.length) throw new ExpressionError(`longer than ${limits.length} characters`, at);
  if (height(expr) > limits.depth) throw new ExpressionError(`nests deeper than ${limits.depth} levels`, at);
  return expr;
}

const cache = new Map<string, Expr | ExpressionError>();

/** Parses the expression after a leading "=", once per source text. Throws ExpressionError. */
export function parse(source: string): Expr {
  let found = cache.get(source);
  if (!found) {
    try {
      const body = source.startsWith("=") ? 1 : 0;
      if (source.length - body > limits.length) throw new ExpressionError(`longer than ${limits.length} characters`, body);
      const parser = new Parser(source, body);
      const expr = parser.expression();
      if (parser.token.kind !== "end") throw new ExpressionError(`unexpected "${parser.token.text}"`, parser.token.at);
      found = finish(expr, source.length - body, body);
    } catch (error) {
      if (!(error instanceof ExpressionError)) throw error;
      found = error;
    }
    if (cache.size > 1000) cache.clear();
    cache.set(source, found);
  }
  if (found instanceof ExpressionError) throw found;
  return found;
}

export type TemplatePart = string | { key: string; format?: string } | { expr: Expr; format?: string };

/** Splits a template into literal text, {key[:format]} and {=expression[:format]} parts, or returns the error. */
export function parseTemplate(text: string): TemplatePart[] | string {
  const parts: TemplatePart[] = [];
  let literal = "";
  const format = (name: string) => {
    const trimmed = name.trim();
    if (!formats.has(trimmed)) throw `unknown format "${trimmed}"; use one of ${[...formats].join(", ")}`;
    return trimmed;
  };
  try {
    for (let index = 0; index < text.length;) {
      const character = text[index];
      if (character === "{" && text[index + 1] === "{") {
        literal += "{";
        index += 2;
      } else if (character === "{" && text[index + 1] === "=") {
        let parser: Parser;
        let expr: Expr;
        try {
          parser = new Parser(text, index + 2);
          expr = parser.expression();
        } catch (error) {
          if (error instanceof ExpressionError) throw `invalid expression: ${error.message}`;
          throw error;
        }
        const end = parser.token;
        let style: string | undefined;
        let close: number;
        if (end.kind === "symbol" && end.text === ":") {
          close = text.indexOf("}", end.at);
          if (close < 0) throw "unclosed placeholder: add the closing }";
          style = format(text.slice(end.at + 1, close));
        } else if (end.kind === "symbol" && end.text === "}") {
          close = end.at;
        } else if (end.kind === "end") {
          throw "unclosed placeholder: add the closing }";
        } else {
          throw `invalid expression: unexpected "${end.text}"`;
        }
        try {
          finish(expr, end.at - index - 2, index + 2);
        } catch (error) {
          if (error instanceof ExpressionError) throw `invalid expression: ${error.message}`;
          throw error;
        }
        if (literal) parts.push(literal);
        literal = "";
        parts.push({ expr, format: style });
        index = close + 1;
      } else if (character === "{") {
        const close = text.indexOf("}", index + 1);
        if (close < 0) throw "unclosed placeholder: add the closing }";
        const body = text.slice(index + 1, close);
        const colon = body.indexOf(":");
        const key = (colon < 0 ? body : body.slice(0, colon)).trim();
        if (!key || key.includes("{")) throw "empty placeholder: write {key} or {key:format}";
        if (literal) parts.push(literal);
        literal = "";
        parts.push({ key, format: colon < 0 ? undefined : format(body.slice(colon + 1)) });
        index = close + 1;
      } else if (character === "}") {
        if (text[index + 1] !== "}") throw "unmatched }: write }} for a literal brace";
        literal += "}";
        index += 2;
      } else {
        literal += character;
        index += 1;
      }
    }
  } catch (error) {
    if (typeof error === "string") return error;
    throw error;
  }
  if (literal) parts.push(literal);
  return parts;
}

// Calendar arithmetic on days since 1970-01-01 in the proleptic Gregorian calendar.
const floorDiv = (x: number, y: number) => Math.floor(x / y);
function daysFromCivil(year: number, month: number, day: number): number {
  const y = month <= 2 ? year - 1 : year;
  const era = floorDiv(y, 400);
  const yoe = y - era * 400;
  const doy = floorDiv(153 * (month + (month > 2 ? -3 : 9)) + 2, 5) + day - 1;
  const doe = yoe * 365 + floorDiv(yoe, 4) - floorDiv(yoe, 100) + doy;
  return era * 146097 + doe - 719468;
}

function civilFromDays(days: number): [number, number, number] {
  const z = days + 719468;
  const era = floorDiv(z, 146097);
  const doe = z - era * 146097;
  const yoe = floorDiv(doe - floorDiv(doe, 1460) + floorDiv(doe, 36524) - floorDiv(doe, 146096), 365);
  const doy = doe - (365 * yoe + floorDiv(yoe, 4) - floorDiv(yoe, 100));
  const mp = floorDiv(5 * doy + 2, 153);
  const day = doy - floorDiv(153 * mp + 2, 5) + 1;
  const month = mp < 10 ? mp + 3 : mp - 9;
  return [yoe + era * 400 + (month <= 2 ? 1 : 0), month, day];
}

const inRange = (days: number) => {
  const year = civilFromDays(days)[0];
  return year >= 1 && year <= 9999;
};
const isLeap = (year: number) => (year % 4 === 0 && year % 100 !== 0) || year % 400 === 0;
const mod = (x: number, y: number) => x - y * Math.floor(x / y);

const offsetFormats = new Map<string, Intl.DateTimeFormat>();
/** Seconds the time zone is ahead of UTC at the instant. */
function zoneOffset(seconds: number, timeZone: string): number {
  let formatter = offsetFormats.get(timeZone);
  if (!formatter) {
    formatter = new Intl.DateTimeFormat("en-US", {
      timeZone, hourCycle: "h23", year: "numeric", month: "numeric", day: "numeric", hour: "numeric", minute: "numeric", second: "numeric",
    });
    offsetFormats.set(timeZone, formatter);
  }
  const whole = Math.floor(seconds);
  const parts: Record<string, number> = {};
  for (const part of formatter.formatToParts(whole * 1000)) if (part.type !== "literal") parts[part.type] = Number(part.value);
  const local = daysFromCivil(parts.year, parts.month, parts.day) * 86400 + parts.hour * 3600 + parts.minute * 60 + parts.second;
  return local - whole;
}

type Local = { days: number; seconds: number; fraction: number };
function local(instant: number, timeZone: string): Local {
  const whole = Math.floor(instant);
  const shifted = whole + zoneOffset(whole, timeZone);
  const days = Math.floor(shifted / 86400);
  return { days, seconds: shifted - days * 86400, fraction: instant - whole };
}

// The instant of a local time: the earlier one when the clock repeats it, the end of the gap when the clock skips it
// (a day that starts at 01:00 starts there).
function instant(days: number, seconds: number, timeZone: string): number {
  const wall = days * 86400 + seconds;
  const before = wall - zoneOffset(wall - 86400, timeZone), after = wall - zoneOffset(wall + 86400, timeZone);
  const fits = [before, after].filter((candidate) => candidate + zoneOffset(candidate, timeZone) === wall);
  return fits.length ? Math.min(...fits) : before;
}

export type Environment = {
  value(key: string): Value | undefined;
  now: number;
  timeZone: string;
  locale: string;
  index?: number;
  /** `key`, only with `unit`, is the data key whose own value this is, so it reads like `{key:unit}`. */
  format(value: Value, format: string | undefined, key?: string): string;
};

const isDate = (value: Value | undefined): value is DateValue => typeof value === "object";
const isWhole = (value: number) => Number.isInteger(value);
const finite = (value: number) => (Math.abs(value) < limits.magnitude ? value : undefined);

export function truthy(value: Value | undefined): boolean {
  if (value === undefined) return false;
  if (typeof value === "boolean") return value;
  if (typeof value === "number") return value !== 0;
  if (typeof value === "string") return value.length > 0;
  return true;
}

function pad2(value: number, width = 2) {
  return String(value).padStart(width, "0");
}

/** The value as plain text: numbers without grouping and with up to 6 fraction digits, dates as YYYY-MM-DD. */
export function plainText(value: Value, timeZone: string): string {
  if (typeof value === "string") return value;
  if (typeof value === "boolean") return value ? "true" : "false";
  if (isDate(value)) {
    const [year, month, day] = civilFromDays(local(value.date, timeZone).days);
    return `${year < 0 ? "-" : ""}${pad2(Math.abs(year), 4)}-${pad2(month)}-${pad2(day)}`;
  }
  if (isWhole(value)) return String(value + 0);
  let whole: number, millionths: number;
  if (Math.abs(value) * 1e6 < 2 ** 53) {
    const scaled = Math.floor(Math.abs(value) * 1e6 + 0.5);
    [whole, millionths] = [Math.floor(scaled / 1e6), scaled - Math.floor(scaled / 1e6) * 1e6];
  } else {
    [whole, millionths] = [Math.floor(Math.abs(value)), Math.floor((Math.abs(value) - Math.floor(Math.abs(value))) * 1e6 + 0.5)];
  }
  const fraction = String(millionths).padStart(6, "0").replace(/0+$/, "");
  const sign = value < 0 && whole + millionths > 0 ? "-" : "";
  return sign + String(whole) + (fraction ? "." + fraction : "");
}

const nameLists = new Map<string, string[]>();
function names(kind: "weekday" | "month", number: number, style: string, locale: string): string | undefined {
  if (!styles.includes(style) || !isWhole(number) || number < 1 || number > (kind === "weekday" ? 7 : 12)) return undefined;
  const id = `${kind} ${style} ${locale}`;
  let list = nameLists.get(id);
  if (!list) {
    const formatter = new Intl.DateTimeFormat(locale, { [kind]: style, timeZone: "UTC", calendar: "gregory" });
    const monday = { year: 2024, month: 0, day: 1 };
    list = Array.from({ length: kind === "weekday" ? 7 : 12 }, (_, i) =>
      formatter.format(kind === "weekday" ? Date.UTC(monday.year, monday.month, monday.day + i) : Date.UTC(monday.year, i, 1)));
    nameLists.set(id, list);
  }
  return list[number - 1];
}

function compare(op: string, left: Value, right: Value): boolean | undefined {
  if (op === "==" || op === "!=") {
    const same = isDate(left) && isDate(right) ? left.date === right.date : left === right;
    return op === "==" ? same : !same;
  }
  let l: number | string, r: number | string;
  if (typeof left === "number" && typeof right === "number") [l, r] = [left, right];
  else if (typeof left === "string" && typeof right === "string") [l, r] = [left, right];
  else if (isDate(left) && isDate(right)) [l, r] = [left.date, right.date];
  else return undefined;
  switch (op) {
    case "<": return l < r;
    case "<=": return l <= r;
    case ">": return l > r;
    default: return l >= r;
  }
}

function arithmetic(op: string, left: Value, right: Value, env: Environment): Value | undefined {
  if (op === "+" && (typeof left === "string" || typeof right === "string")) {
    return plainText(left, env.timeZone) + plainText(right, env.timeZone);
  }
  if (typeof left !== "number" || typeof right !== "number") return undefined;
  switch (op) {
    case "+": return finite(left + right);
    case "-": return finite(left - right);
    case "*": return finite(left * right);
    case "/": return right === 0 ? undefined : finite(left / right);
    default: return right === 0 ? undefined : finite(left - right * Math.floor(left / right));
  }
}

export function evaluate(expr: Expr, env: Environment): Value | undefined {
  switch (expr.kind) {
    case "literal": return expr.value;
    case "name": {
      if (expr.name === "now" || expr.name === "date.now") return { date: env.now };
      if (expr.name === "index") return env.index;
      const value = env.value(expr.name);
      return typeof value === "number" ? finite(value) : value;
    }
    case "unary": {
      if (expr.op === "not") return !truthy(evaluate(expr.operand, env));
      const value = evaluate(expr.operand, env);
      return typeof value === "number" ? -value + 0 : undefined;
    }
    case "conditional":
      return truthy(evaluate(expr.test, env)) ? evaluate(expr.then, env) : evaluate(expr.otherwise, env);
    case "binary": {
      if (expr.op === "and") return truthy(evaluate(expr.left, env)) && truthy(evaluate(expr.right, env));
      if (expr.op === "or") return truthy(evaluate(expr.left, env)) || truthy(evaluate(expr.right, env));
      const left = evaluate(expr.left, env);
      if (expr.op === "??") return left ?? evaluate(expr.right, env);
      const right = evaluate(expr.right, env);
      if (left === undefined || right === undefined) return undefined;
      return comparisons.has(expr.op) ? compare(expr.op, left, right) : arithmetic(expr.op, left, right, env);
    }
    case "call": {
      if (expr.name === "item") {
        const [query, slot, field] = [expr.args[0], evaluate(expr.args[1], env), expr.args[2]];
        if (query.kind !== "literal" || field.kind !== "literal" || typeof slot !== "number" || !Number.isInteger(slot) || slot < 1 || slot >= 1e15) return undefined;
        return evaluate({ kind: "name", name: itemKey(String(query.value), slot, String(field.value)) }, env);
      }
      if (expr.name !== "format") return call(expr.name, expr.args.map((arg) => evaluate(arg, env)), env);
      const style = evaluate(expr.args[1], env);
      return typeof style !== "string" || !formats.has(style) ? undefined : formatted(expr.args[0], env, style);
    }
  }
}

/** The value, with the data key it is when the expression returns a key's value unchanged: the key itself, the branch a condition takes or the side of `??` that has a value. */
function sourced(expr: Expr, env: Environment): { value: Value | undefined; key?: string } {
  if (expr.kind === "name" && expr.name !== "now" && expr.name !== "index") return { value: evaluate(expr, env), key: expr.name };
  if (expr.kind === "conditional") return sourced(truthy(evaluate(expr.test, env)) ? expr.then : expr.otherwise, env);
  if (expr.kind === "binary" && expr.op === "??") {
    const first = sourced(expr.left, env);
    return first.value === undefined ? sourced(expr.right, env) : first;
  }
  return { value: evaluate(expr, env) };
}

/** The value as text in the format; with `unit`, a data key's own value reads like `{key:unit}`, with the key's unit. */
export function formatted(expr: Expr, env: Environment, style: string | undefined): string | undefined {
  if (style !== "unit") {
    const value = evaluate(expr, env);
    return value === undefined ? undefined : env.format(value, style);
  }
  const { value, key } = sourced(expr, env);
  return value === undefined ? undefined : env.format(value, style, key);
}

function call(name: string, args: (Value | undefined)[], env: Environment): Value | undefined {
  const number = (index: number) => (typeof args[index] === "number" ? (args[index] as number) : undefined);
  const whole = (index: number) => {
    const value = number(index);
    return value !== undefined && isWhole(value) ? value : undefined;
  };
  const date = (index: number) => (index < args.length ? (isDate(args[index]) ? (args[index] as DateValue).date : undefined) : env.now);
  const today = () => local(env.now, env.timeZone).days;
  const startOf = (days: number): DateValue => ({ date: instant(days, 0, env.timeZone) });
  const civil = (year: number, month: number, day: number) => {
    const months = year * 12 + month - 1;
    const days = daysFromCivil(Math.floor(months / 12), mod(months, 12) + 1, 1) + day - 1;
    return inRange(days) ? days : undefined;
  };
  switch (name) {
    case "min": case "max": {
      if (args.some((arg) => typeof arg !== "number")) return undefined;
      return (name === "min" ? Math.min : Math.max)(...(args as number[]));
    }
    case "abs": case "floor": case "ceil": {
      const value = number(0);
      if (value === undefined) return undefined;
      return (name === "abs" ? Math.abs(value) : name === "floor" ? Math.floor(value) : Math.ceil(value)) + 0;
    }
    case "round": {
      const value = number(0), digits = args.length > 1 ? whole(1) : 0;
      if (value === undefined || digits === undefined || digits < 0 || digits > 6) return undefined;
      const factor = 10 ** digits;
      return finite((Math.sign(value) * Math.floor(Math.abs(value) * factor + 0.5)) / factor + 0);
    }
    case "clamp": {
      const [value, low, high] = [number(0), number(1), number(2)];
      if (value === undefined || low === undefined || high === undefined || low > high) return undefined;
      return Math.min(high, Math.max(low, value));
    }
    case "today": return startOf(today());
    case "date": {
      const [y, m, d] = [whole(0), whole(1), whole(2)];
      if (y === undefined || m === undefined || d === undefined) return undefined;
      const days = civil(y, m, d);
      return days === undefined ? undefined : startOf(days);
    }
    case "nextDate": {
      const [m, d] = [whole(0), whole(1)];
      if (m === undefined || d === undefined) return undefined;
      const year = civilFromDays(today())[0];
      const days = civil(year, m, d);
      if (days === undefined) return undefined;
      const next = days >= today() ? days : civil(year + 1, m, d);
      return next === undefined ? undefined : startOf(next);
    }
    case "daysUntil": {
      const value = date(0);
      return value === undefined ? undefined : local(value, env.timeZone).days - today();
    }
    case "daysBetween": {
      const [from, to] = [date(0), date(1)];
      return from === undefined || to === undefined ? undefined : local(to, env.timeZone).days - local(from, env.timeZone).days;
    }
    case "addDays": {
      const [value, count] = [date(0), whole(1)];
      if (value === undefined || count === undefined) return undefined;
      const { days, seconds, fraction } = local(value, env.timeZone);
      if (!inRange(days + count)) return undefined;
      return { date: instant(days + count, seconds, env.timeZone) + fraction };
    }
    case "calendarURL": {
      // calshow: counts seconds from 2001-01-01 UTC.
      const value = date(0);
      const seconds = value === undefined ? undefined : Math.floor(value - 978_307_200);
      return seconds === undefined || Math.abs(seconds) >= 1e15 ? undefined : `calshow:${seconds + 0}`;
    }
    case "reminderURL": return typeof args[0] === "string" && args[0] ? `x-apple-reminderkit://REMCDReminder/${args[0]}` : undefined;
    case "weekdayName": case "monthName": {
      const value = number(0), style = args.length > 1 ? args[1] : "long";
      if (value === undefined || typeof style !== "string") return undefined;
      return names(name === "weekdayName" ? "weekday" : "month", value, style, env.locale);
    }
    case "text": return args[0] === undefined ? undefined : plainText(args[0], env.timeZone);
    case "has": {
      const key = args[0];
      if (typeof key !== "string") return undefined;
      if (key === "index") return env.index !== undefined;
      return key === "now" || key === "date.now" || env.value(key) !== undefined;
    }
    case "pad": {
      const [value, width] = [whole(0), whole(1)];
      if (value === undefined || width === undefined || width < 1 || width > 10 || Math.abs(value) >= 1e15) return undefined;
      return (value < 0 ? "-" : "") + String(Math.abs(value)).padStart(width, "0");
    }
  }
  const value = date(0);
  if (value === undefined) return undefined;
  const { days, seconds } = local(value, env.timeZone);
  const [year, month, day] = civilFromDays(days);
  const weekday = mod(days + 3, 7) + 1;
  const thursday = days - weekday + 4;
  const weekYear = civilFromDays(thursday)[0];
  switch (name) {
    case "day": return day;
    case "month": return month;
    case "year": return year;
    case "weekday": return weekday;
    case "week": return Math.floor((thursday - daysFromCivil(weekYear, 1, 1)) / 7) + 1;
    case "weekYear": return weekYear;
    case "dayOfYear": return days - daysFromCivil(year, 1, 1) + 1;
    case "daysInYear": return isLeap(year) ? 366 : 365;
    case "daysInMonth": return daysFromCivil(month === 12 ? year + 1 : year, month === 12 ? 1 : month + 1, 1) - daysFromCivil(year, month, 1);
    case "hour": return Math.floor(seconds / 3600);
    default: return Math.floor(seconds / 60) % 60;
  }
}

/** The text literals the expression can return as they are, such as both branches of a condition. */
export function resultTexts(expr: Expr): string[] {
  if (expr.kind === "literal") return typeof expr.value === "string" ? [expr.value] : [];
  if (expr.kind === "conditional") return [...resultTexts(expr.then), ...resultTexts(expr.otherwise)];
  if (expr.kind === "binary" && expr.op === "??") return [...resultTexts(expr.left), ...resultTexts(expr.right)];
  return [];
}

/** The types the expression's branches can result in, leaving out combinations that give no value, and its problems; `name` types a data key, `index` or `state.<name>`, or reports it. */
export function check(expr: Expr, name: (key: string) => { type: Type; issue?: string }): { types: Type[]; issues: string[] } {
  const issues: string[] = [];
  const fits = (type: Type, wanted: Type) => type === wanted || type === "any" || wanted === "any";
  const describe = (type: Type) => (type === "bool" ? "true or false" : type === "any" ? "a value" : type === "text" ? "text" : `a ${type}`);
  const unique = (types: Type[]) => [...new Set(types)];
  function plus(left: Type, right: Type): Type | undefined {
    if (left === "text" || right === "text") return "text";
    if (fits(left, "number") && fits(right, "number")) return left === "any" || right === "any" ? "any" : "number";
    return undefined;
  }
  type Visited = { type: Type; results: Type[] };
  const leaf = (type: Type): Visited => ({ type, results: [type] });
  const returning = (type: Type, operands: { results: Type[]; wanted: Type }[]): Visited =>
    ({ type, results: operands.every(({ results, wanted }) => results.some((result) => fits(result, wanted))) ? [type] : [] });
  function visit(expr: Expr): Visited {
    switch (expr.kind) {
      case "literal": return leaf(typeof expr.value === "number" ? "number" : typeof expr.value === "string" ? "text" : "bool");
      case "name": {
        if (expr.name === "now" || expr.name === "date.now") return leaf("date");
        const found = name(expr.name);
        if (found.issue) issues.push(found.issue);
        return leaf(found.type);
      }
      case "unary": {
        const operand = visit(expr.operand);
        if (expr.op === "not") return leaf("bool");
        if (!fits(operand.type, "number")) issues.push(`- needs a number, not ${describe(operand.type)}`);
        return returning("number", [{ results: operand.results, wanted: "number" }]);
      }
      case "conditional": {
        visit(expr.test);
        const [then, otherwise] = [visit(expr.then), visit(expr.otherwise)];
        return { type: then.type === otherwise.type ? then.type : "any", results: unique([...then.results, ...otherwise.results]) };
      }
      case "binary": {
        const [left, right] = [visit(expr.left), visit(expr.right)];
        switch (expr.op) {
          case "and": case "or": case "==": case "!=": return leaf("bool");
          case "??": return { type: left.type === right.type ? left.type : "any", results: unique([...left.results, ...right.results]) };
          case "<": case "<=": case ">": case ">=":
            if (left.type === "bool" || right.type === "bool" || (left.type !== "any" && right.type !== "any" && left.type !== right.type)) {
              issues.push(`${expr.op} compares two numbers, texts or dates, not ${describe(left.type)} and ${describe(right.type)}`);
            }
            return leaf("bool");
          case "+": {
            const results = unique(left.results.flatMap((a) => right.results.flatMap((b) => plus(a, b) ?? [])));
            const type = plus(left.type, right.type);
            if (type === undefined) {
              issues.push(`+ adds numbers or joins text, not ${describe(left.type)} and ${describe(right.type)}`);
              return { type: "any", results };
            }
            return { type, results };
          }
          default:
            if (!fits(left.type, "number") || !fits(right.type, "number")) issues.push(`${expr.op} needs numbers, not ${describe(left.type)} and ${describe(right.type)}`);
            return returning("number", [{ results: left.results, wanted: "number" }, { results: right.results, wanted: "number" }]);
        }
      }
      case "call": {
        if (expr.name === "has") {
          const [key] = expr.args;
          if (key.kind === "literal" && typeof key.value === "string" && key.value !== "now" && key.value !== "date.now") {
            const found = name(key.value);
            if (found.issue) issues.push(found.issue);
          }
          return leaf("bool");
        }
        if (expr.name === "item") {
          const [query, slot, field] = expr.args;
          const index = visit(slot);
          if (!fits(index.type, "number")) issues.push(`item() argument 2 must be a number, not ${describe(index.type)}`);
          if (query.kind !== "literal" || field.kind !== "literal") return leaf("any");
          const found = name(itemKey(String(query.value), 1, String(field.value)));
          if (found.issue) issues.push(found.issue);
          return leaf(found.type);
        }
        const signature = functions[expr.name];
        const operands = expr.args.map((arg, index) => {
          const wanted = signature.args[Math.min(index, signature.args.length - 1)];
          const operand = visit(arg);
          if (!fits(operand.type, wanted)) issues.push(`${expr.name}() argument ${index + 1} must be ${describe(wanted)}, not ${describe(operand.type)}`);
          if (arg.kind === "literal" && typeof arg.value === "string" && index === 1) {
            if ((expr.name === "weekdayName" || expr.name === "monthName") && !styles.includes(arg.value)) {
              issues.push(`${expr.name}() style must be ${styles.join(", ")}`);
            }
            if (expr.name === "format" && !formats.has(arg.value)) {
              issues.push(`unknown format "${arg.value}"; use one of ${[...formats].join(", ")}`);
            }
          }
          return { results: operand.results, wanted };
        });
        return returning(signature.returns, operands);
      }
    }
  }
  return { types: visit(expr).results, issues: [...new Set(issues)] };
}
