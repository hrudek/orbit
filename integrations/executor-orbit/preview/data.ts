import catalog from "./catalog.json" with { type: "json" };

type Binding = { kind: string; display?: string; symbol?: string };
export const bindings: Record<string, Binding> = catalog.bindings;
export type Data = Record<string, string | number | null>;
type State = Record<string, { kind?: string; initial?: string | number | boolean; min?: number; max?: number }>;
const timeZone: string = catalog.timeZone;
export const defaultLocale: string = catalog.locale;
const localeKey = "@locale";

// State reads like the app's MiniAppState: numbers start at 0 within min and max, flags read as 1 or 0,
// lists start empty and expose their count.
export function samples(state: State = {}, overrides: Data = {}, now = catalog.now, locale = defaultLocale): Data {
  const values: Data = { ...catalog.samples };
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

// Number, unit and date text like the app's DataContext and UnitFormatter for the sample locale.
function numeric(value: number, style: string, locale: string, unit?: Binding): string {
  const region = new Intl.Locale(locale).maximize().region ?? "";
  const us = ["US", "LR", "MM"].includes(region), imperial = us || region === "GB";
  const digits = (n: number, max = 0, min = max, grouping = true) =>
    n.toLocaleString(locale, { minimumFractionDigits: min, maximumFractionDigits: max, useGrouping: grouping });
  const withUnit = (n: number, symbol: string, max = 1, min = 0) => digits(n, max, min) + "\u00a0" + symbol;
  switch (unit?.display ?? style) {
    case "plain": return digits(value, 6, 0, false);
    case "count": return digits(value);
    case "decimal": return digits(value, 1);
    case "percent": return value.toLocaleString(locale, { style: "percent", maximumFractionDigits: unit ? 1 : 0 });
    case "duration": {
      const minutes = Math.round(Math.max(0, value) / 60);
      const parts = minutes >= 60 ? { hours: Math.floor(minutes / 60), minutes: minutes % 60 } : { minutes };
      const Duration = (Intl as unknown as { DurationFormat?: new (l: string, o: object) => { format(d: object): string } }).DurationFormat;
      if (Duration) return new Duration(locale, { style: "short", minutesDisplay: minutes ? "auto" : "always" }).format(parts);
      return [parts.hours && parts.hours + " hr", parts.minutes && parts.minutes + " min"].filter(Boolean).join(", ") || "0 min";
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

export function format(data: Data, key: number | string, style = "plain"): string {
  const locale = String(data[localeKey] ?? defaultLocale);
  const value = typeof key === "number" ? key : data[key];
  if (value == null) return "–";
  const binding = typeof key === "string" ? bindings[key] : undefined;
  if (typeof value === "number") {
    if (binding?.display === "temperature" && String(key).startsWith("weather.") && ["plain", "number", "unit"].includes(style)) {
      return weatherDegrees(value, style, locale);
    }
    return numeric(value, style, locale, style === "unit" ? binding ?? { kind: "number", display: "count" } : undefined);
  }
  if (binding?.kind !== "date") return value;
  const date = new Date(value);
  if (!Number.isFinite(date.valueOf())) return "–";
  const part = (options: Intl.DateTimeFormatOptions) => date.toLocaleString(locale, { timeZone, ...options });
  if (style === "weekday") return part({ weekday: "long" });
  const day = part({ day: "2-digit", month: "2-digit", year: "numeric" });
  const time = part({ timeStyle: "short" });
  return style === "date" ? day : style === "time" ? time : day + ", " + time;
}

export function template(data: Data, text: string) {
  return text.replace(/{{|}}|{([^{}:]+)(?::([^{}]+))?}/g, (token, key, style) =>
    key ? format(data, key.trim(), style?.trim()) : token[0]);
}
