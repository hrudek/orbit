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

function numeric(value: number, style: string, symbol = ""): string {
  const digits = (n: number, places = 0) => n.toLocaleString("en-US", {
    minimumFractionDigits: places, maximumFractionDigits: places,
  });
  switch (style) {
    case "plain": return String(value);
    case "decimal": return digits(value, 1);
    case "percent": return digits(value * 100) + "%";
    case "duration": {
      const minutes = Math.round(value / 60);
      return [Math.floor(minutes / 60) && Math.floor(minutes / 60) + " hr", minutes % 60 && minutes % 60 + " min"]
        .filter(Boolean).join(", ") || "0 min";
    }
    case "distance": return digits(value / 1000, 1) + " km";
    case "height": return digits(value, 2) + " m";
    case "length": return value < 1 ? digits(value * 100) + " cm" : digits(value, 2) + " m";
    case "weight": return digits(value, 1) + " kg";
    case "energy": return digits(value) + " kcal";
    case "temperature": return digits(value, 1) + " °C";
    case "speed": return digits(value * 3.6, 1) + " km/h";
    case "water": return value < 1000 ? digits(value) + " ml" : digits(value / 1000, 1) + " l";
    case "swimDistance": return digits(value) + " m";
    case "depth": return digits(value, 1) + " m";
    case "symbol": return digits(value) + " " + symbol;
    default: return digits(value);
  }
}

export function format(data: Data, key: number | string, style = "plain"): string {
  const value = typeof key === "number" ? key : data[key];
  if (value == null) return "–";
  const binding = typeof key === "string" ? bindings[key] : undefined;
  if (typeof value === "number") return style === "unit"
    ? numeric(value, binding?.display ?? "count", binding?.symbol) : numeric(value, style);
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
