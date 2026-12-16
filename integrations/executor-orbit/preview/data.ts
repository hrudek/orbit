import catalog from "./catalog.json" with { type: "json" };

type Binding = { kind: string; display?: string; symbol?: string };
export const bindings: Record<string, Binding> = catalog.bindings;
export type Data = Record<string, string | number | null>;
type State = Record<string, { initial?: string | number }>;

export function samples(state: State = {}, overrides: Data = {}, now = catalog.now): Data {
  const values: Data = { ...catalog.samples };
  for (const [name, field] of Object.entries(state)) values["state." + name] = field.initial ?? null;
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
  const iso = date.toISOString();
  if (style === "weekday") return date.toLocaleString("en-GB", { weekday: "long", timeZone: "UTC" });
  const day = iso.slice(0, 10).split("-").reverse().join("/");
  const time = iso.slice(11, 16);
  return style === "date" ? day : style === "time" ? time : day + ", " + time;
}

export function template(data: Data, text: string) {
  return text.replace(/{{|}}|{([^{}:]+)(?::([^{}]+))?}/g, (token, key, style) =>
    key ? format(data, key.trim(), style?.trim()) : token[0]);
}
