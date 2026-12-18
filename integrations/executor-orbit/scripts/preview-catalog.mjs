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

const sampleFile = new URL("fixtures/sample-data.json", docs);
if (!existsSync(sampleFile)) throw new Error("docs/fixtures/sample-data.json is missing");
const { now, timeZone, locale: fixtureLocale, defaults, values } = read(sampleFile);
const locale = fixtureLocale.replace("_", "-");
const samples = {};
for (const [key, { kind, display, sfSymbol }] of Object.entries(bindings)) {
  samples[key] = kind === "number" ? defaults.number[display ?? "plain"] : defaults[sfSymbol ? "symbolName" : kind];
}
for (const [key, value] of Object.entries(values)) samples[key] = value.text ?? value.number ?? value.date;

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
writeFileSync(new URL("../preview/catalog.json", import.meta.url), JSON.stringify({ bindings, grid, icons, ink, license, samples, now, timeZone, locale, workoutActivities: Object.values(source.workoutActivities) }));
