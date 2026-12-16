import { existsSync, readFileSync, writeFileSync } from "node:fs";
import { deflateSync } from "node:zlib";

const docs = new URL("../../../docs/", import.meta.url);
const read = (file) => JSON.parse(readFileSync(file, "utf8"));
const source = read(new URL("data-bindings.json", docs));
const bindings = {};
for (const { keys } of source.sources) {
  for (const { key, kind, display, symbol } of keys) bindings[key] = { kind, display, symbol };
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

const file = new URL("icons/icons.json", docs);
const fixture = !existsSync(file);
const { grid, icons } = read(fixture ? new URL("../test/icons.json", import.meta.url) : file);
const license = fixture ? undefined : readFileSync(new URL("icons/PHOSPHOR-LICENSE.txt", docs), "utf8");
for (const name in icons) icons[name] = deflateSync(JSON.stringify(icons[name])).toString("base64");
writeFileSync(new URL("../preview/catalog.json", import.meta.url), JSON.stringify({ bindings, grid, icons, license }));
