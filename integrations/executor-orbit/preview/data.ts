import catalog from "./catalog.json" with { type: "json" };

type Binding = { kind: string; display?: string; symbol?: string };
export const bindings: Record<string, Binding> = catalog.bindings;
export type Data = Record<string, string | number | null>;
type State = Record<string, { initial?: string | number }>;

const examples: Record<string, number> = {
  count: 3, decimal: 23.4, percent: 0.97, duration: 27120, distance: 4200, height: 1.8,
  length: 0.74, weight: 72.5, energy: 420, temperature: 36.6, speed: 1.44, water: 1500,
  swimDistance: 1500, depth: 12.5, symbol: 62,
};

const scene: Data = {
  "health.steps.today": 6843, "health.steps.goal": 10000, "health.steps.progress": 0.6843,
  "weather.sunrise": "2026-12-16T08:30:00Z", "weather.sunset": "2026-12-16T16:25:00Z",
  "location.place": "Elmsted", "location.name": "Elmsted", "weather.temperature": 10,
  "weather.condition": "Meist sonnig", "weather.code": 1, "weather.symbol": "cloud.sun.fill",
  "weather.icon": "weather.partly-day", "weather.high": 11, "weather.low": 7,
  "weather.precipitation": 0.1, "device.battery.state": "Charging", "device.battery.charging": 1,
  "motion.activity": "Walking", "motion.activity.symbol": "figure.walk",
};

[
  ["16", 10, "partly-day", "cloud.sun", "Meist sonnig"],
  ["16:25", 10, "sunset", "sunset", "Sonnenuntergang"],
  ["17", 9, "cloud", "cloud", "Bewölkt"],
  ["18", 8, "cloud", "cloud", "Bewölkt"],
  ["19", 7, "partly-night", "cloud.moon", "Teils bewölkt"],
  ["20", 7, "cloud", "cloud", "Bewölkt"],
].forEach(([time, temperature, icon, symbol, condition], i) => {
  const hour = `weather.hour${i + 1}.`;
  scene[hour + "time"] = time;
  scene[hour + "temperature"] = temperature;
  scene[hour + "icon"] = "weather." + icon;
  scene[hour + "symbol"] = symbol + ".fill";
  scene[hour + "condition"] = condition;
  scene[hour + "precipitation"] = 0.1;
});

export function samples(state: State = {}, overrides: Data = {}, now = "2026-12-16T16:00:00Z"): Data {
  const data: Data = {};
  for (const [key, { kind, display }] of Object.entries(bindings)) {
    if (kind === "date") data[key] = now;
    else if (kind === "number") data[key] = examples[display ?? "count"];
    else if (key.endsWith(".title")) data[key] = key.startsWith("calendar") ? "Team meeting" : "Buy groceries";
    else if (key.endsWith(".name")) data[key] = "Alex";
    else if (key.endsWith(".color")) data[key] = "#007AFF";
    else data[key] = "Sample";
  }
  for (const [name, field] of Object.entries(state)) data["state." + name] = field.initial ?? null;
  return { ...data, ...scene, ...overrides, "date.now": now };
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
