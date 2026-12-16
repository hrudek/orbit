// Builds docs/icons/icons.json (Phosphor icons from npm plus Orbit's weather glyphs) and the name lists the
// validators use. --check compares instead of writing; --preview <file.html> writes the weather glyphs as an HTML
// page for drawing them.
import { execFileSync } from "node:child_process";
import { createHash } from "node:crypto";
import { mkdtempSync, readFileSync, readdirSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";

const phosphor = {
  version: "2.1.1",
  integrity: "sha512-v4ARvrip4qBCImOE5rmPUylOEK4iiED9ZyKjcvzuezqMaiRASCHKcRIuvvxL/twvLpkfnEODCOJp5dM4eZilxQ==",
};
// Phosphor also has thin, light and duotone; validators accept them for older manifests and Orbit draws them as
// regular, which keeps the file that every app and widget target bundles small.
const weights = ["regular", "fill", "bold"];
const legacyWeights = ["thin", "light", "duotone"];
const roles = ["main", "cloud", "sun", "moon", "rain", "snow", "fog", "bolt", "sunrise", "sunset"];

const path = (relative) => fileURLToPath(new URL(`../${relative}`, import.meta.url));
const fail = (message) => {
  console.error(`generate-icons: ${message}`);
  process.exit(1);
};

function unpackPhosphor() {
  const dir = mkdtempSync(join(tmpdir(), "orbit-icons-"));
  const [packed] = JSON.parse(execFileSync("npm", ["pack", `@phosphor-icons/core@${phosphor.version}`, "--json", "--pack-destination", dir],
    { encoding: "utf8", stdio: ["ignore", "pipe", "inherit"] }));
  const tarball = join(dir, packed.filename);
  const integrity = `sha512-${createHash("sha512").update(readFileSync(tarball)).digest("base64")}`;
  if (integrity !== phosphor.integrity) fail(`@phosphor-icons/core@${phosphor.version} has integrity ${integrity}, expected ${phosphor.integrity}`);
  execFileSync("tar", ["-xzf", tarball, "-C", dir]);
  return { root: join(dir, "package"), cleanup: () => rmSync(dir, { recursive: true, force: true }) };
}

function phosphorLayers(svg, file) {
  const elements = [...svg.matchAll(/<(\w+)([^>]*?)\/?>/g)].filter(([, tag]) => tag !== "svg");
  return elements.map(([element, tag, attributes]) => {
    if (tag !== "path") fail(`${file}: unexpected <${tag}>`);
    const d = /\sd="([^"]+)"/.exec(attributes)?.[1];
    if (!d) fail(`${file}: path without d in ${element}`);
    const opacity = Number(/\sopacity="([^"]+)"/.exec(attributes)?.[1] ?? 1);
    return { d, role: "main", opacity };
  });
}

function readPhosphor(root) {
  const icons = {};
  for (const weight of weights) {
    const suffix = weight === "regular" ? ".svg" : `-${weight}.svg`;
    for (const file of readdirSync(join(root, "assets", weight)).sort()) {
      if (!file.endsWith(suffix)) fail(`${weight}/${file}: unexpected file name`);
      const name = file.slice(0, -suffix.length);
      if (!/^[a-z0-9][a-z0-9-]*$/.test(name)) fail(`${weight}/${file}: unexpected icon name`);
      (icons[name] ??= {})[weight] = phosphorLayers(readFileSync(join(root, "assets", weight, file), "utf8"), `${weight}/${file}`);
    }
  }
  for (const [name, byWeight] of Object.entries(icons)) {
    const missing = weights.filter((weight) => !byWeight[weight]);
    if (missing.length) fail(`${name}: missing ${missing.join(", ")}`);
  }
  return { icons, license: readFileSync(join(root, "LICENSE"), "utf8").replace(/\r\n/g, "\n") };
}

const gap = 14;
const number = (value) => String(Math.round(value * 100) / 100);
const point = ([x, y]) => `${number(x)} ${number(y)}`;
const circle = (cx, cy, r) => ({ cx, cy, r });
const grow = (c, by) => circle(c.cx, c.cy, c.r + by);
const angle = (c, [x, y]) => Math.atan2(y - c.cy, x - c.cx);
const at = (c, a) => [c.cx + c.r * Math.cos(a), c.cy + c.r * Math.sin(a)];
const inside = (c, [x, y]) => Math.hypot(x - c.cx, y - c.cy) < c.r - 1e-6;
const turn = (a) => ((a % (2 * Math.PI)) + 2 * Math.PI) % (2 * Math.PI);

function arc(c, to, clockwise, from) {
  const span = clockwise ? turn(angle(c, to) - angle(c, from)) : turn(angle(c, from) - angle(c, to));
  return `A${number(c.r)} ${number(c.r)} 0 ${span > Math.PI ? 1 : 0} ${clockwise ? 1 : 0} ${point(to)}`;
}

function intersections(a, b) {
  const d = Math.hypot(b.cx - a.cx, b.cy - a.cy);
  if (d >= a.r + b.r || d <= Math.abs(a.r - b.r)) return [];
  const along = (a.r * a.r - b.r * b.r + d * d) / (2 * d);
  const across = Math.sqrt(a.r * a.r - along * along);
  const [ux, uy] = [(b.cx - a.cx) / d, (b.cy - a.cy) / d];
  const [mx, my] = [a.cx + along * ux, a.cy + along * uy];
  return [[mx - across * uy, my + across * ux], [mx + across * uy, my - across * ux]];
}

function difference(base, cutters) {
  const circles = [base, ...cutters];
  const arcs = [];
  circles.forEach((c, index) => {
    const cuts = circles.flatMap((other, otherIndex) => otherIndex === index ? [] : intersections(c, other))
      .map((p) => turn(angle(c, p))).sort((a, b) => a - b);
    const bounds = cuts.length ? cuts : [0, Math.PI];
    bounds.forEach((start, k) => {
      const end = k + 1 < bounds.length ? bounds[k + 1] : bounds[0] + 2 * Math.PI;
      const middle = at(c, (start + end) / 2);
      const others = circles.filter((_, otherIndex) => otherIndex !== index && otherIndex !== 0);
      const keep = index === 0 ? !others.some((o) => inside(o, middle)) : inside(base, middle) && !others.some((o) => inside(o, middle));
      if (!keep) return;
      const [from, to] = index === 0 ? [at(c, start), at(c, end)] : [at(c, end), at(c, start)];
      arcs.push({ c, from, to, clockwise: index === 0 });
    });
  });
  const near = (p, q) => Math.hypot(p[0] - q[0], p[1] - q[1]) < 1e-6;
  const loops = [];
  while (arcs.length) {
    const loop = [arcs.shift()];
    while (!near(loop.at(-1).to, loop[0].from)) {
      const next = arcs.findIndex((candidate) => near(candidate.from, loop.at(-1).to));
      if (next < 0) fail("weather glyph outline does not close");
      loop.push(...arcs.splice(next, 1));
    }
    loops.push(`M${point(loop[0].from)}${loop.map((part) => arc(part.c, part.to, part.clockwise, part.from)).join("")}Z`);
  }
  return loops.join("");
}

const disc = (c) => `M${point([c.cx - c.r, c.cy])}A${number(c.r)} ${number(c.r)} 0 1 1 ${point([c.cx + c.r, c.cy])}` +
  `A${number(c.r)} ${number(c.r)} 0 1 1 ${point([c.cx - c.r, c.cy])}Z`;

function capsule(from, to, width) {
  const length = Math.hypot(to[0] - from[0], to[1] - from[1]);
  const [nx, ny] = [(-(to[1] - from[1]) / length) * width / 2, ((to[0] - from[0]) / length) * width / 2];
  const r = number(width / 2);
  return `M${point([from[0] + nx, from[1] + ny])}L${point([to[0] + nx, to[1] + ny])}A${r} ${r} 0 0 0 ${point([to[0] - nx, to[1] - ny])}` +
    `L${point([from[0] - nx, from[1] - ny])}A${r} ${r} 0 0 0 ${point([from[0] + nx, from[1] + ny])}Z`;
}

function cloud(circles, base) {
  const parts = [];
  for (let k = 0; k + 1 < circles.length; k++) {
    const crossing = intersections(circles[k], circles[k + 1]).sort((a, b) => a[1] - b[1])[0];
    if (!crossing) fail("cloud circles must overlap");
    parts.push(crossing);
  }
  const first = circles[0];
  const last = circles.at(-1);
  const start = [first.cx, base];
  const stops = [...parts, [last.cx, base]];
  let from = start;
  const d = [`M${point(start)}`];
  circles.forEach((c, k) => {
    d.push(arc(c, stops[k], true, from));
    from = stops[k];
  });
  return {
    d: `${d.join("")}Z`,
    circles,
    covers: (p, by) => circles.some((c) => inside(grow(c, by), p)) ||
      (p[0] > first.cx && p[0] < last.cx && p[1] > Math.min(...circles.map((c) => c.cy)) && p[1] < base + by),
  };
}

function rays(center, inner, outer, width, angles, clear = () => true) {
  return angles.map((degrees) => degrees * Math.PI / 180)
    .map((a) => [[center.cx + inner * Math.cos(a), center.cy + inner * Math.sin(a)], [center.cx + outer * Math.cos(a), center.cy + outer * Math.sin(a)]])
    .filter(([from, to]) => [0, 0.25, 0.5, 0.75, 1].every((t) => clear([from[0] + (to[0] - from[0]) * t, from[1] + (to[1] - from[1]) * t], width / 2)))
    .map(([from, to]) => capsule(from, to, width)).join("");
}

const every45 = [0, 45, 90, 135, 180, 225, 270, 315];
const fullCloud = cloud([circle(68, 164, 44), circle(126, 112, 66), circle(190, 160, 48)], 208);
const highCloud = cloud([circle(64, 128, 40), circle(120, 82, 60), circle(190, 124, 44)], 168);
const smallCloud = cloud([circle(104, 182, 34), circle(150, 146, 50), circle(204, 178, 38)], 216);
const smallNightCloud = cloud([circle(96, 180, 36), circle(146, 142, 52), circle(202, 176, 38)], 214);

function behind(base, front) {
  return difference(base, front.circles.map((c) => grow(c, gap)));
}

const sun = circle(128, 128, 52);
const partlySun = circle(92, 104, 40);
const moonCut = (c) => circle(c.cx + c.r * 0.62, c.cy - c.r * 0.5, c.r * 0.86);
const moon = circle(120, 136, 88);
const partlyMoon = circle(96, 106, 62);

function precipitation(kind) {
  switch (kind) {
    case "drizzle":
      return [[88, 196], [128, 196], [168, 196], [108, 228], [148, 228]].map(([x, y]) => disc(circle(x, y, 10))).join("");
    case "rain":
      return [[84, 188], [132, 188], [180, 188]].map(([x, y]) => capsule([x, y], [x - 14, y + 44], 18)).join("");
    case "snow":
      return [[80, 196], [128, 196], [176, 196], [104, 232], [152, 232]].map(([x, y]) => disc(circle(x, y, 12))).join("");
    case "fog":
      return [capsule([56, 196], [200, 196], 18), capsule([88, 230], [228, 230], 18)].join("");
    case "storm":
      return "M142 180L88 228L122 228L104 252L172 202L138 202L156 180Z";
    default:
      return fail(`unknown precipitation ${kind}`);
  }
}

function horizonGlyph(role, up) {
  const half = circle(128, 176, 56);
  const top = `M${point([half.cx - half.r, half.cy])}A${number(half.r)} ${number(half.r)} 0 0 1 ${point([half.cx + half.r, half.cy])}Z`;
  const arrow = up
    ? `M128 16L162 50L144 50L144 74L112 74L112 50L94 50Z`
    : `M128 76L162 42L144 42L144 18L112 18L112 42L94 42Z`;
  return {
    fill: [{
      d: top + rays(half, 74, 98, 18, [-160, -125, -55, -20]) + capsule([24, 208], [232, 208], 20) + arrow,
      role,
      opacity: 1,
    }],
  };
}

const layer = (role, d) => ({ d, role, opacity: 1 });
const glyphs = {
  "weather.clear-day": { fill: [layer("sun", disc(sun) + rays(sun, 74, 104, 20, every45))] },
  "weather.clear-night": { fill: [layer("moon", difference(moon, [moonCut(moon)]))] },
  "weather.partly-day": {
    fill: [
      layer("sun", behind(partlySun, smallCloud) +
        rays(partlySun, 56, 80, 18, every45, (p, r) => !smallCloud.covers(p, gap + r))),
      layer("cloud", smallCloud.d),
    ],
  },
  "weather.partly-night": {
    fill: [
      layer("moon", difference(partlyMoon, [moonCut(partlyMoon), ...smallNightCloud.circles.map((c) => grow(c, gap))])),
      layer("cloud", smallNightCloud.d),
    ],
  },
  "weather.cloud": { fill: [layer("cloud", fullCloud.d)] },
  "weather.fog": { fill: [layer("cloud", highCloud.d), layer("fog", precipitation("fog"))] },
  "weather.drizzle": { fill: [layer("cloud", highCloud.d), layer("rain", precipitation("drizzle"))] },
  "weather.rain": { fill: [layer("cloud", highCloud.d), layer("rain", precipitation("rain"))] },
  "weather.snow": { fill: [layer("cloud", highCloud.d), layer("snow", precipitation("snow"))] },
  "weather.storm": { fill: [layer("cloud", highCloud.d), layer("bolt", precipitation("storm"))] },
  "weather.sunrise": horizonGlyph("sunrise", true),
  "weather.sunset": horizonGlyph("sunset", false),
};

const preview = process.argv.indexOf("--preview");
if (preview > 0) {
  const colors = { cloud: "#CDD6F4", sun: "#F9E2AF", moon: "#B4BEFE", rain: "#74C7EC", snow: "#CDD6F4", fog: "#A6ADC8", bolt: "#F9E2AF", sunrise: "#F9E2AF", sunset: "#FAB387" };
  const svg = (layers, size, colored) => `<svg width="${size}" height="${size}" viewBox="0 0 256 256">${layers.map((l) =>
    `<path d="${l.d}" fill="${colored ? colors[l.role] : "#CDD6F4"}" opacity="${l.opacity}"/>`).join("")}</svg>`;
  const rows = Object.entries(glyphs).map(([name, { fill }]) =>
    `<div style="display:flex;gap:16px;align-items:center;color:#A6ADC8;font:13px sans-serif">${svg(fill, 128, true)}${svg(fill, 128, false)}` +
    `${svg(fill, 17, true)}${svg(fill, 17, false)}${svg(fill, 34, true)}<span>${name}</span></div>`).join("");
  writeFileSync(process.argv[preview + 1], `<body style="background:#1E1E2E;display:grid;grid-template-columns:1fr 1fr;gap:12px;padding:16px">${rows}</body>`);
  process.exit(0);
}

const { root, cleanup } = unpackPhosphor();
let read;
try {
  read = readPhosphor(root);
} finally {
  cleanup();
}
const icons = { ...read.icons };
for (const [name, glyph] of Object.entries(glyphs)) {
  if (icons[name]) fail(`${name} is already a Phosphor icon`);
  for (const { role } of glyph.fill) if (!roles.includes(role)) fail(`${name}: unknown role ${role}`);
  icons[name] = glyph;
}
const names = Object.keys(icons).sort();
const license = `Phosphor Icons ${phosphor.version} (npm @phosphor-icons/core), MIT, see docs/icons/PHOSPHOR-LICENSE.txt. ` +
  "The weather.* glyphs are drawn for Orbit, MIT, see LICENSE.";
const iconsJSON = [
  "{",
  `  "version": 1,`,
  `  "grid": 256,`,
  `  "license": ${JSON.stringify(license)},`,
  `  "icons": {`,
  names.map((name) => `    ${JSON.stringify(name)}: ${JSON.stringify(icons[name])}`).join(",\n"),
  "  }",
  "}",
  "",
].join("\n");
JSON.parse(iconsJSON);

const phosphorNames = Object.keys(read.icons).sort().join(" ");
const glyphNames = Object.keys(glyphs).sort();
const generated = "Generated from docs/icons/icons.json by scripts/generate-icons.mjs. Do not edit.";
const swift = `// ${generated}
extension MiniAppIcons {
    static let weights: [String] = ${JSON.stringify(weights).replace(/,/g, ", ")}
    static let legacyWeights: [String] = ${JSON.stringify(legacyWeights).replace(/,/g, ", ")}
    static let roles: [String] = ${JSON.stringify(roles).replace(/,/g, ", ")}
    static let glyphNames: Set<String> = [
${glyphNames.map((name) => `        ${JSON.stringify(name)},`).join("\n")}
    ]
    static let phosphorNames = Set("${phosphorNames}".split(separator: " ").map(String.init))
}
`;
const typescript = `// ${generated}
export const iconWeights = ${JSON.stringify(weights)};
export const legacyIconWeights = ${JSON.stringify(legacyWeights)};
export const glyphNames: ReadonlySet<string> = new Set(${JSON.stringify(glyphNames)});
export const phosphorNames: ReadonlySet<string> = new Set("${phosphorNames}".split(" "));
`;

const outputs = [
  ["docs/icons/icons.json", iconsJSON],
  ["docs/icons/PHOSPHOR-LICENSE.txt", read.license],
  ["Shared/MiniApp/Icons.generated.swift", swift],
  ["integrations/executor-orbit/icons.ts", typescript],
];
const check = process.argv.includes("--check");
let stale = false;
for (const [relative, content] of outputs) {
  let current = "";
  try {
    current = readFileSync(path(relative), "utf8");
  } catch {}
  if (current === content) continue;
  if (check) {
    console.error(`${relative} is out of date: run node scripts/generate-icons.mjs`);
    stale = true;
  } else {
    writeFileSync(path(relative), content);
  }
}
if (stale) process.exit(1);
