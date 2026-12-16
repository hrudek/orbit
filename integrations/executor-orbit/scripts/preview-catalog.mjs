import { existsSync, readFileSync, writeFileSync } from "node:fs";
import { deflateSync } from "node:zlib";
import svgpath from "svgpath";

const docs = new URL("../../../docs/", import.meta.url);
const read = (file) => JSON.parse(readFileSync(file, "utf8"));
const source = read(new URL("data-bindings.json", docs));
const bindings = {};
for (const { keys } of source.sources) {
  for (const { key, kind, display, symbol, sfSymbol } of keys) bindings[key] = { kind, display, symbol, sfSymbol };
}
for (const group of [...source.quantities, ...source.categories]) {
  for (const type of group.types) {
    const suffixes = source.aggregations[type.aggregation ?? "category"];
    const values = type.values || group.values ? source.aggregations.categoryValue : [];
    for (const { suffix, kind, display } of [...suffixes, ...values]) {
      bindings[`health.${type.id}.${suffix}`] = { kind, display: display ?? type.display, symbol: type.symbol };
    }
  }
}

const examples = {
  count: 3, decimal: 23.4, percent: 0.97, duration: 27120, distance: 4200, height: 1.8,
  length: 0.74, weight: 72.5, energy: 420, temperature: 36.6, speed: 1.44, water: 1500,
  swimDistance: 1500, depth: 12.5, symbol: 62,
};

const sampleFile = new URL("fixtures/sample-data.json", docs);
const shared = existsSync(sampleFile) ? read(sampleFile) : undefined;
const now = shared?.now ?? "2026-12-16T16:00:00+01:00";
const timeZone = shared?.timeZone ?? "Europe/Berlin";
const locale = (shared?.locale ?? "de-DE").replace("_", "-");
const defaults = shared?.defaults ?? { number: examples, date: now, symbolName: "star.fill", text: "Sample" };
const samples = {};
for (const [key, { kind, display, sfSymbol }] of Object.entries(bindings)) {
  samples[key] = kind === "number" ? defaults.number[display ?? "plain"] : defaults[sfSymbol ? "symbolName" : kind];
}
const scene = shared ? {} : {
  "health.steps.today": 6843, "health.steps.goal": 10000, "health.steps.progress": 0.6843,
  "weather.sunrise": "2026-12-16T08:30:00+01:00", "weather.sunset": "2026-12-16T16:25:00+01:00",
  "weather.temperature": 10,
  "weather.condition": "Meist sonnig", "weather.code": 1, "weather.symbol": "cloud.sun.fill",
  "weather.icon": "weather.partly-day", "weather.high": 11, "weather.low": 7,
  "weather.precipitation": 0.1,
};

for (const [key, value] of Object.entries(shared?.values ?? {})) {
  if (!key.startsWith("location.")) scene[key] = value.text ?? value.number ?? value.date;
}

const sunsetStrip = [
  ["16", 10, "partly-day", "cloud.sun", "Meist sonnig"],
  ["16:25", 10, "sunset", "sunset", "Sonnenuntergang"],
  ["17", 9, "cloud", "cloud", "Bewölkt"],
  ["18", 8, "cloud", "cloud", "Bewölkt"],
  ["19", 7, "partly-night", "cloud.moon", "Teils bewölkt"],
  ["20", 7, "cloud", "cloud", "Bewölkt"],
];
if (scene["weather.hour2.time"] !== "16:25") {
  for (const [i, [time, temperature, icon, symbol, condition]] of sunsetStrip.entries()) {
    const hour = `weather.hour${i + 1}.`;
    scene[hour + "time"] = time;
    scene[hour + "temperature"] = temperature;
    scene[hour + "icon"] = "weather." + icon;
    scene[hour + "symbol"] = symbol + ".fill";
    scene[hour + "condition"] = condition;
    scene[hour + "precipitation"] = 0.1;
  }
}

Object.assign(samples, scene, { "location.place": "Elmsted", "location.name": "Elmsted" });

const file = new URL("icons/icons.json", docs);
if (!existsSync(file)) throw new Error("docs/icons/icons.json is missing; run node scripts/generate-icons.mjs at the repository root");
const { grid, icons } = read(file);
const license = readFileSync(new URL("icons/PHOSPHOR-LICENSE.txt", docs), "utf8");
function inkBox(layers) {
  const box = [Infinity, Infinity, -Infinity, -Infinity];
  const add = (x, y) => box.splice(0, 4, Math.min(box[0], x), Math.min(box[1], y), Math.max(box[2], x), Math.max(box[3], y));
  for (const { d } of layers) {
    svgpath(d).abs().unshort().unarc().iterate((s, _, x, y) => {
      if (s[0] !== "C") {
        if (s.length > 2) add(s.at(-2), s.at(-1));
        return;
      }
      for (let t = 0; t <= 1; t += 1 / 16) {
        const u = 1 - t;
        add(u ** 3 * x + 3 * u * u * t * s[1] + 3 * u * t * t * s[3] + t ** 3 * s[5], u ** 3 * y + 3 * u * u * t * s[2] + 3 * u * t * t * s[4] + t ** 3 * s[6]);
      }
    });
  }
  return box.map((value) => Math.round(value * 10) / 10);
}
const ink = {};
for (const [name, weights] of Object.entries(icons)) {
  for (const [weight, layers] of Object.entries(weights)) {
    const box = inkBox(layers);
    if (box[0] < 0 || box[1] < 0 || box[2] > grid || box[3] > grid) (ink[name] ??= {})[weight] = box;
  }
}
for (const name in icons) icons[name] = deflateSync(JSON.stringify(icons[name])).toString("base64");
writeFileSync(new URL("../preview/catalog.json", import.meta.url), JSON.stringify({ bindings, grid, icons, ink, license, samples, now, timeZone, locale }));
