import catalog from "./catalog.json" with { type: "json" };
import { evaluate, formatted, parse, parseTemplate, plainText, truthy, type Environment, type Value } from "../expression.js";
import { fieldKind, inferKind, querySamples, queryUnit } from "../queries.js";

type Binding = { kind: string; display?: string; symbol?: string };
export const bindings: Record<string, Binding> = catalog.bindings;
/** The binding of a data key; only the catalog's own keys, never Object.prototype's. */
export const binding = (key: string): Binding | undefined => (Object.hasOwn(bindings, key) ? bindings[key] : undefined);
/** Whether a key reads as a date; a query field of unknown kind as Orbit infers it from the value. */
const isDate = (key: string, value: unknown) =>
  (binding(key)?.kind ?? fieldKind(key) ?? (key.startsWith("query.") ? inferKind(value) : undefined)) === "date";
export type Data = Record<string, string | number | null>;
type State = Record<string, { kind?: string; initial?: string | number | boolean; min?: number; max?: number }>;
export const defaultTimeZone: string = catalog.timeZone;
export const defaultLocale: string = catalog.locale;
const localeKey = "@locale";
const indexKey = "@index";

// State reads like the app's MiniAppState: numbers start at 0 within min and max, flags read as 1 or 0,
// lists start empty and expose their count. Queries fill every slot up to their limit.
export function samples(state: State = {}, overrides: Data = {}, now = catalog.now, locale = defaultLocale, queries: Record<string, unknown> = {}): Data {
  const values: Data = { ...catalog.samples };
  for (const [name, query] of Object.entries(queries)) Object.assign(values, querySamples(name, query, now, overrides));
  for (const [name, { kind, initial, min, max }] of Object.entries(state)) {
    const key = "state." + name;
    if (kind === "flag") values[key] = initial === true ? 1 : 0;
    else if (kind === "list") {
      values[key] = "";
      values[key + ".count"] = 0;
    } else if (kind === "text") values[key] = typeof initial === "string" ? initial : "";
    else values[key] = Math.min(max ?? Infinity, Math.max(min ?? -Infinity, typeof initial === "number" ? initial : 0));
  }
  return { ...values, ...overrides, "date.now": now, [localeKey]: locale };
}

// Number, unit and date text like the app's DataContext and UnitFormatter for the sample locale. Like Foundation's
// NumberFormatter, the last digit rounds half to even: 2.5 reads 2, 3.5 reads 4.
const halfEven = { roundingMode: "halfEven" } as Intl.NumberFormatOptions;
function numeric(value: number, style: string, locale: string, unit?: Binding): string {
  const region = new Intl.Locale(locale).maximize().region ?? "";
  const us = ["US", "LR", "MM"].includes(region), imperial = us || region === "GB";
  const digits = (n: number, max = 0, min = max, grouping = true) =>
    n.toLocaleString(locale, { minimumFractionDigits: min, maximumFractionDigits: max, useGrouping: grouping, ...halfEven });
  const withUnit = (n: number, symbol: string, max = 1, min = 0) => digits(n, max, min) + "\u00a0" + symbol;
  switch (unit?.display ?? style) {
    case "plain": return digits(value, 6, 0, false);
    case "count": return digits(value);
    case "decimal": return digits(value, 1);
    case "percent": return value.toLocaleString(locale, { style: "percent", maximumFractionDigits: unit ? 1 : 0, ...halfEven });
    case "duration": {
      const minutes = Math.round(Math.max(0, value) / 60);
      const parts = minutes >= 60 ? { hours: Math.floor(minutes / 60), minutes: minutes % 60 } : { minutes };
      const Duration = (Intl as unknown as { DurationFormat?: new (l: string, o: object) => { format(d: object): string } }).DurationFormat;
      // Intl.DurationFormat rejects durations of 2^53 seconds or more.
      if (Duration && minutes * 60 < 2 ** 53) {
        return new Duration(locale, { style: "short", minutesDisplay: minutes ? "auto" : "always" }).format(parts);
      }
      const unit = (n: number, name: string) => n.toLocaleString(locale, { style: "unit", unit: name, unitDisplay: "short" });
      return [parts.hours && unit(parts.hours, "hour"), parts.minutes && unit(parts.minutes, "minute")].filter(Boolean).join(", ") || unit(0, "minute");
    }
    case "distance": return imperial ? withUnit(value / 1609.344, "mi", 2) : withUnit(value / 1000, "km", 2);
    case "height": {
      if (!imperial) return withUnit(value, "m", 2, 2);
      const inches = Math.round(value / 0.0254);
      return `${Math.floor(inches / 12)}′\u00a0${inches % 12}″`;
    }
    case "length": return imperial ? withUnit(value / 0.0254, "in") : value < 1 ? withUnit(value * 100, "cm") : withUnit(value, "m", 2);
    case "weight": return us ? withUnit(value / 0.45359237, "lb") : withUnit(value, "kg");
    case "energy": return withUnit(value, "kcal", 0);
    case "temperature": return us ? withUnit(value * 9 / 5 + 32, "°F") : withUnit(value, "°C");
    case "speed": return imperial ? withUnit(value * 3600 / 1609.344, "mph") : withUnit(value * 3.6, "km/h");
    case "water": return us ? withUnit(value / 29.5735295625, "fl oz") : value < 1000 ? withUnit(value, "ml", 0) : withUnit(value / 1000, "l", 2);
    case "swimDistance": return us ? withUnit(value / 0.9144, "yd", 0) : withUnit(value, "m", 0);
    case "depth": return us ? withUnit(value / 0.3048, "ft") : withUnit(value, "m");
    case "symbol": return withUnit(value, unit!.symbol!);
    default: return digits(value);
  }
}

// Weather temperatures round half up to whole degrees before plain, number and unit text.
function weatherDegrees(value: number, style: string, locale: string) {
  const region = new Intl.Locale(locale).maximize().region ?? "";
  const us = style === "unit" && ["US", "LR", "MM"].includes(region);
  const degrees = us ? value * 9 / 5 + 32 : value;
  const rounded = Math.floor(degrees) + (degrees - Math.floor(degrees) >= 0.5 ? 1 : 0);
  const text = rounded.toLocaleString(locale, { maximumFractionDigits: 0 });
  return style === "unit" ? text + "\u00a0" + (us ? "°F" : "°C") : text;
}

/** Text for a value like the app's DataContext.format; `key` is the data key whose own value it is. */
export function formatValue(value: Value, style = "plain", locale = defaultLocale, timeZone = defaultTimeZone, key?: string): string {
  const unit = key === undefined ? undefined : binding(key) ?? queryUnit(key);
  if (typeof value === "number" && unit?.display === "temperature" && key!.startsWith("weather.") && ["plain", "number", "unit"].includes(style)) {
    return weatherDegrees(value, style, locale);
  }
  if (typeof value === "string") return value;
  if (typeof value === "boolean") return plainText(value, timeZone);
  if (typeof value === "number") return numeric(value, style, locale, style === "unit" ? unit ?? { kind: "number", display: "count" } : undefined);
  const date = new Date(value.date * 1000);
  const part = (options: Intl.DateTimeFormatOptions) => date.toLocaleString(locale, { timeZone, ...options });
  if (style === "weekday") return part({ weekday: "long" });
  const day = part({ day: "2-digit", month: "2-digit", year: "numeric" });
  // Foundation puts a narrow no-break space between the time and AM/PM.
  const time = new Intl.DateTimeFormat(locale, { timeZone, timeStyle: "short" }).formatToParts(date)
    .map((p, i, parts) => p.type === "literal" && !p.value.trim() &&
      [parts[i - 1]?.type, parts[i + 1]?.type].includes("dayPeriod") ? "\u202f" : p.value).join("");
  return style === "date" ? day : style === "time" ? time : day + ", " + time;
}

function dataValue(data: Data, key: string): Value | undefined {
  const value = Object.hasOwn(data, key) ? data[key] : undefined;
  if (value == null) return undefined;
  if (typeof value === "number" || !isDate(key, value)) return value;
  const time = Date.parse(value);
  return Number.isFinite(time) ? { date: time / 1000 } : undefined;
}

export function format(data: Data, key: number | string, style = "plain"): string {
  const value = typeof key === "number" ? key : dataValue(data, key);
  if (value === undefined) return "–";
  return formatValue(value, style, String(data[localeKey] ?? defaultLocale), defaultTimeZone, typeof key === "string" ? key : undefined);
}

/** The data with `index` set, for the items of a repeat. */
export const withIndex = (data: Data, index: number): Data => ({ ...data, [indexKey]: index });

export function environment(data: Data): Environment {
  const locale = String(data[localeKey] ?? defaultLocale);
  return {
    value: (key) => dataValue(data, key),
    now: Date.parse(String(data["date.now"])) / 1000,
    timeZone: defaultTimeZone,
    locale,
    index: typeof data[indexKey] === "number" ? data[indexKey] : undefined,
    format: (value, style, key) => formatValue(value, style, locale, defaultTimeZone, key),
  };
}

/** The value of an operand: a number, a data key or an expression starting with "=". */
export function operand(data: Data, value: number | string | undefined): Value | undefined {
  if (typeof value === "number" || value === undefined) return value;
  if (!value.startsWith("=")) return dataValue(data, value);
  try {
    return evaluate(parse(value), environment(data));
  } catch {
    return undefined;
  }
}

/** An operand as text: a number or a computed value in the format, a data key like a template's {key:format}. */
export function formatOperand(data: Data, value: number | string | undefined, style = "plain"): string {
  if (typeof value !== "string" || !value.startsWith("=")) return value === undefined ? "–" : format(data, value, style);
  try {
    return formatted(parse(value), environment(data), style) ?? "–";
  } catch {
    return "–";
  }
}

/** A component's `when`: shown without one, hidden when it is false, has no value or does not parse. */
export function shown(data: Data, when: string | undefined): boolean {
  if (when === undefined) return true;
  try {
    return truthy(evaluate(parse(when), environment(data)));
  } catch {
    return false;
  }
}

export function template(data: Data, text: string) {
  const parts = parseTemplate(text);
  if (typeof parts === "string") return text;
  const env = environment(data);
  return parts.map((part) => {
    if (typeof part === "string") return part;
    if ("key" in part) return format(data, part.key, part.format);
    return formatted(part.expr, env, part.format) ?? "–";
  }).join("");
}

// A value as MiniAppNode.Switch reads it: text as is, whole numbers up to 2^53 either way as digits,
// other numbers as Swift's Double description, dates in ISO 8601.
export function rawText(data: Data, key: string): string | undefined {
  const value = Object.hasOwn(data, key) ? data[key] : undefined;
  if (value == null) return undefined;
  if (typeof value === "number") {
    const magnitude = Math.abs(value);
    if (Number.isInteger(value) && magnitude <= 2 ** 53) return String(value);
    if (magnitude >= 2 ** 53 || magnitude < 1e-4) {
      const [digits, exponent] = value.toExponential().split("e");
      return digits + "e" + exponent[0] + exponent.slice(1).padStart(2, "0");
    }
    return String(value);
  }
  if (!isDate(key, value)) return value;
  const date = new Date(value);
  return Number.isFinite(date.valueOf()) ? date.toISOString().replace(/\.\d{3}Z$/, "Z") : undefined;
}
