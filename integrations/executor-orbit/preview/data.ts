import catalog from "./catalog.json" with { type: "json" };

type Binding = { kind: string; display?: string; symbol?: string };
export const bindings: Record<string, Binding> = catalog.bindings;
export type Data = Record<string, string | number | null>;
type State = Record<string, { kind?: string; initial?: string | number | boolean; min?: number; max?: number }>;
const timeZone: string = catalog.timeZone;

// State reads like the app's MiniAppState: numbers start at 0 within min and max, flags read as 1 or 0,
// lists start empty and expose their count.
export function samples(state: State = {}, overrides: Data = {}, now = catalog.now): Data {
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
  return { ...values, ...overrides, "date.now": now };
}

function numeric(value: number, style: string, unit?: Binding): string {
  const digits = (n: number, max = 0, min = 0) => n.toLocaleString("en-US", {
    minimumFractionDigits: min, maximumFractionDigits: max,
  });
  const withUnit = (n: number, symbol: string, max = 1, min = 0) => digits(n, max, min) + "\u00a0" + symbol;
  switch (unit?.display ?? style) {
    case "plain": return String(value);
    case "decimal": return digits(value, 1, 1);
    case "percent": return digits(value * 100, unit ? 1 : 0) + "%";
    case "duration": {
      const minutes = Math.round(Math.max(0, value) / 60);
      const hours = Math.floor(minutes / 60);
      return [hours && hours + " hr", minutes % 60 && minutes % 60 + " min"].filter(Boolean).join(", ") || "0 min";
    }
    case "distance": return withUnit(value / 1000, "km", 2);
    case "height": return withUnit(value, "m", 2, 2);
    case "length": return value < 1 ? withUnit(value * 100, "cm") : withUnit(value, "m", 2);
    case "weight": return withUnit(value, "kg");
    case "energy": return withUnit(value, "kcal", 0);
    case "temperature": return withUnit(value, "°C");
    case "speed": return withUnit(value * 3.6, "km/h");
    case "water": return value < 1000 ? withUnit(value, "ml", 0) : withUnit(value / 1000, "l", 2);
    case "swimDistance": return withUnit(value, "m", 0);
    case "depth": return withUnit(value, "m");
    case "symbol": return withUnit(value, unit!.symbol!);
    default: return digits(value);
  }
}

export function format(data: Data, key: number | string, style = "plain"): string {
  const value = typeof key === "number" ? key : data[key];
  if (value == null) return "–";
  const binding = typeof key === "string" ? bindings[key] : undefined;
  if (typeof value === "number") return numeric(value, style, style === "unit" ? binding : undefined);
  if (binding?.kind !== "date") return value;
  const date = new Date(value);
  if (!Number.isFinite(date.valueOf())) return "–";
  const part = (options: Intl.DateTimeFormatOptions) => date.toLocaleString("en-GB", { timeZone, ...options });
  if (style === "weekday") return part({ weekday: "long" });
  const day = part({ day: "2-digit", month: "2-digit", year: "numeric" });
  const time = part({ hour: "2-digit", minute: "2-digit", hourCycle: "h23" });
  return style === "date" ? day : style === "time" ? time : day + ", " + time;
}

export function template(data: Data, text: string) {
  return text.replace(/{{|}}|{([^{}:]+)(?::([^{}]+))?}/g, (token, key, style) =>
    key ? format(data, key.trim(), style?.trim()) : token[0]);
}
