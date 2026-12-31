// Builds docs/icons/icons.json (Phosphor icons and simple-icons brand logos from npm plus Orbit's weather glyphs) and
// the name lists the
// validators use. --check compares instead of writing; --preview <file.html> writes the weather glyphs as an HTML
// page for drawing them.
import { execFileSync } from "node:child_process";
import { createHash } from "node:crypto";
import { mkdtempSync, readFileSync, readdirSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";

const phosphor = {
  name: "@phosphor-icons/core",
  version: "2.1.1",
  integrity: "sha512-v4ARvrip4qBCImOE5rmPUylOEK4iiED9ZyKjcvzuezqMaiRASCHKcRIuvvxL/twvLpkfnEODCOJp5dM4eZilxQ==",
};
const simpleIcons = {
  name: "simple-icons",
  version: "16.41.0",
  integrity: "sha512-29nOUWjDlGmcPn2IOPbYRsvDDPnQgtI3WHv2Fm/BD4eVe8rtdf+h07v4rAEco0B/jx9H3vsFjPbKZzrbzs/xbQ==",
};
const brands = {
  "brand.anthropic": "anthropic.svg",
  "brand.claude": "claude.svg",
  "brand.cursor": "cursor.svg",
  "brand.deepseek": "deepseek.svg",
  "brand.gemini": "googlegemini.svg",
};
const phosphorBrands = { "brand.openai": "open-ai-logo" };
// Official 24x24 vector brand marks not shipped by simple-icons.
const customBrands = {
  "brand.grok":
    "M9.26905 15.284L17.2479 9.36086C17.6391 9.07047 18.1981 9.18374 18.3845 9.63478C19.3655 12.0135 18.9272 14.8721 16.9755 16.8349C15.0238 18.7976 12.3082 19.228 9.8261 18.2477L7.1146 19.5102C11.0037 22.1834 15.7263 21.5223 18.6774 18.5525C21.0182 16.1985 21.7432 12.9897 21.0653 10.0961L21.0714 10.1023C20.0884 5.85143 21.3131 4.15233 23.8218 0.677913C23.8812 0.595532 23.9406 0.513151 24 0.428711L20.6987 3.74866V3.73836L9.267 15.2861Z" +
    "M7.62249 16.7237C4.83113 14.0422 5.3124 9.89222 7.69417 7.49905C9.45541 5.72786 12.341 5.00497 14.86 6.06768L17.5653 4.81138C17.0779 4.45714 16.4533 4.07613 15.7365 3.80839C12.4966 2.46764 8.6178 3.13492 5.98413 5.78141C3.45081 8.32904 2.65415 12.2463 4.02219 15.5889C5.04412 18.0871 3.36889 19.8541 1.68137 21.6377C1.08337 22.2699 0.483318 22.9022 0 23.5716L7.62045 16.7257Z",
};
const weights = ["regular", "fill", "bold"];
const roles = ["main", "cloud", "sun", "moon", "rain", "snow", "fog", "bolt", "sunrise", "sunset"];

const path = (relative) => fileURLToPath(new URL(`../${relative}`, import.meta.url));
const fail = (message) => {
  console.error(`generate-icons: ${message}`);
  process.exit(1);
};

function unpack({ name, version, integrity: expected }) {
  const dir = mkdtempSync(join(tmpdir(), "orbit-icons-"));
  const [packed] = JSON.parse(execFileSync("npm", ["pack", `${name}@${version}`, "--json", "--pack-destination", dir],
    { encoding: "utf8", stdio: ["ignore", "pipe", "inherit"] }));
  const tarball = join(dir, packed.filename);
  const integrity = `sha512-${createHash("sha512").update(readFileSync(tarball)).digest("base64")}`;
  if (integrity !== expected) fail(`${name}@${version} has integrity ${integrity}, expected ${expected}`);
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

const arity = { M: 2, L: 2, T: 2, H: 1, V: 1, C: 6, S: 4, Q: 4, A: 7, Z: 0 };

function scaledAbsolute(d, scale, file) {
  let index = 0;
  const skip = () => { while (index < d.length && /[\s,]/.test(d[index])) index++; };
  const read = (flag) => {
    skip();
    const match = (flag ? /^[01]/ : /^[-+]?(?:\d*\.\d+|\d+\.?)(?:[eE][-+]?\d+)?/).exec(d.slice(index));
    if (!match) fail(`${file}: bad path data at ${index}`);
    index += match[0].length;
    return Number(match[0]);
  };
  const out = [];
  let current = [0, 0];
  let start = [0, 0];
  let command;
  for (skip(); index < d.length; skip()) {
    if (/[a-zA-Z]/.test(d[index])) command = d[index++];
    else if (!command || /z/i.test(command)) fail(`${file}: number without a command at ${index}`);
    const upper = command.toUpperCase();
    if (!(upper in arity)) fail(`${file}: unknown command ${command}`);
    const relative = command !== upper;
    const args = Array.from({ length: arity[upper] }, (_, k) => read(upper === "A" && (k === 3 || k === 4)));
    const [ox, oy] = relative ? current : [0, 0];
    let points;
    switch (upper) {
      case "Z": points = []; current = start; break;
      case "H": points = [[args[0] + ox, current[1]]]; break;
      case "V": points = [[current[0], args[0] + oy]]; break;
      case "A": points = [[args[5] + ox, args[6] + oy]]; break;
      default: points = Array.from({ length: args.length / 2 }, (_, k) => [args[2 * k] + ox, args[2 * k + 1] + oy]);
    }
    if (points.length) current = points.at(-1);
    if (upper === "M") start = current;
    const scaled = (p) => point([p[0] * scale, p[1] * scale]);
    if (upper === "Z") out.push("Z");
    else if (upper === "H" || upper === "V") out.push(`L${scaled(current)}`);
    else if (upper === "A") out.push(`A${number(args[0] * scale)} ${number(args[1] * scale)} ${number(args[2])} ${args[3]} ${args[4]} ${scaled(current)}`);
    else out.push(`${upper}${points.map(scaled).join(" ")}`);
    if (upper === "M") command = relative ? "l" : "L";
  }
  return out.join("");
}

function readBrands(root) {
  const icons = {};
  for (const [name, file] of Object.entries(brands)) {
    const svg = readFileSync(join(root, "icons", file), "utf8");
    if (!/viewBox="0 0 24 24"/.test(svg)) fail(`${file}: expected viewBox 0 0 24 24`);
    const paths = [...svg.matchAll(/<path\s+d="([^"]+)"/g)];
    if (paths.length !== 1) fail(`${file}: expected one path`);
    icons[name] = { fill: [{ d: scaledAbsolute(paths[0][1], grid / 24, file), role: "main", opacity: 1 }] };
  }
  return { icons, license: readFileSync(join(root, "LICENSE.md"), "utf8").replace(/\r\n/g, "\n") };
}

const grid = 256;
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
const fullCloud = cloud([circle(68, 164, 44), circle(124, 124, 58), circle(190, 160, 48)], 208);
const highCloud = cloud([circle(64, 128, 40), circle(120, 82, 60), circle(190, 124, 44)], 168);
const smallCloud = cloud([circle(104, 182, 34), circle(150, 146, 50), circle(204, 178, 38)], 216);
const smallNightCloud = cloud([circle(96, 180, 36), circle(146, 142, 52), circle(202, 176, 38)], 214);

function behind(base, front) {
  return difference(base, front.circles.map((c) => grow(c, gap)));
}

const sun = circle(128, 128, 52);
const partlySun = circle(72, 112, 40);
const moonCut = (c) => circle(c.cx + c.r * 0.62, c.cy - c.r * 0.5, c.r * 0.86);
const moon = circle(120, 136, 88);
const partlyMoon = circle(80, 122, 62);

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
const drawn = {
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

// Ink boxes in points of the matching SF Symbols at font size 17, measured in a widget render of
// docs/fixtures/glyph-parity (anti-aliased edge included). Each glyph gets the same ink area, centered in the grid.
const footprints = {
  "weather.clear-day": [18, 18],
  "weather.clear-night": [16.7, 17],
  "weather.partly-day": [24.7, 17.3],
  "weather.partly-night": [22, 14.3],
  "weather.cloud": [20, 13.3],
  "weather.fog": [19, 18.7],
  "weather.drizzle": [19, 19.3],
  "weather.rain": [19, 19.3],
  "weather.snow": [19, 20],
  "weather.storm": [19, 20],
  "weather.sunrise": [21.7, 17.7],
  "weather.sunset": [21.7, 17.7],
};
const antialiasedEdge = 0.4;

const commands = (d) => [...d.matchAll(/([MLAZ])([^MLAZ]*)/g)].map(([, c, args]) => [c, args.trim() ? args.trim().split(/[\s,]+/).map(Number) : []]);

function arcPoints(from, [r, , , large, sweep, x, y]) {
  const [hx, hy] = [(from[0] - x) / 2, (from[1] - y) / 2];
  const half = Math.hypot(hx, hy);
  const radius = Math.max(r, half);
  const k = (large !== sweep ? 1 : -1) * Math.sqrt(Math.max(0, radius * radius - half * half)) / half;
  const [ox, oy] = [k * hy, -k * hx];
  const [cx, cy] = [ox + (from[0] + x) / 2, oy + (from[1] + y) / 2];
  const start = Math.atan2(hy - oy, hx - ox);
  let span = Math.atan2(-hy - oy, -hx - ox) - start;
  if (!sweep && span > 0) span -= 2 * Math.PI;
  if (sweep && span < 0) span += 2 * Math.PI;
  return Array.from({ length: 65 }, (_, i) => [cx + radius * Math.cos(start + span * i / 64), cy + radius * Math.sin(start + span * i / 64)]);
}

function inkBox(layers) {
  const box = [Infinity, Infinity, -Infinity, -Infinity];
  const add = ([x, y]) => box.splice(0, 4, Math.min(box[0], x), Math.min(box[1], y), Math.max(box[2], x), Math.max(box[3], y));
  for (const { d } of layers) {
    let at = [0, 0];
    for (const [c, args] of commands(d)) {
      if (c === "Z") continue;
      if (c === "A") arcPoints(at, args).forEach(add);
      at = args.slice(-2);
      add(at);
    }
  }
  return box;
}

function fit(name, layers) {
  const [x0, y0, x1, y1] = inkBox(layers);
  const [width, height] = footprints[name].map((value) => (value - antialiasedEdge) * 256 / 17);
  const scale = Math.sqrt(width * height / ((x1 - x0) * (y1 - y0)));
  const [cx, cy] = [(x0 + x1) / 2, (y0 + y1) / 2];
  const move = (x, y) => point([128 + (x - cx) * scale, 128 + (y - cy) * scale]);
  return layers.map(({ d, ...rest }) => ({
    d: commands(d).map(([c, args]) => c === "Z" ? "Z" : c === "A"
      ? `A${number(args[0] * scale)} ${number(args[1] * scale)} ${args[2]} ${args[3]} ${args[4]} ${move(args[5], args[6])}`
      : `${c}${move(args[0], args[1])}`).join(""),
    ...rest,
  }));
}

const glyphs = Object.fromEntries(Object.entries(drawn).map(([name, { fill }]) => [name, { fill: fit(name, fill) }]));

const preview = process.argv.indexOf("--preview");
if (preview > 0) {
  const colors = { cloud: "#CDD6F4", sun: "#F9E2AF", moon: "#B4BEFE", rain: "#74C7EC", snow: "#CDD6F4", fog: "#A6ADC8", bolt: "#F9E2AF", sunrise: "#F9E2AF", sunset: "#FAB387" };
  const svg = (layers, size, colored) => {
    const [x0, y0, x1, y1] = inkBox(layers);
    const margin = Math.ceil(Math.max(0, -x0, -y0, x1 - 256, y1 - 256) * size / 256);
    return `<svg width="${size}" height="${size}" viewBox="0 0 256 256" overflow="visible" style="margin:${margin}px">${layers.map((l) =>
      `<path d="${l.d}" fill="${colored ? colors[l.role] : "#CDD6F4"}" opacity="${l.opacity}"/>`).join("")}</svg>`;
  };
  const rows = Object.entries(glyphs).map(([name, { fill }]) =>
    `<div style="display:flex;gap:16px;align-items:center;color:#A6ADC8;font:13px sans-serif">${svg(fill, 128, true)}${svg(fill, 128, false)}` +
    `${svg(fill, 17, true)}${svg(fill, 17, false)}${svg(fill, 34, true)}<span>${name}</span></div>`).join("");
  writeFileSync(process.argv[preview + 1], `<body style="background:#1E1E2E;display:grid;grid-template-columns:1fr 1fr;gap:12px;padding:16px">${rows}</body>`);
  process.exit(0);
}

function readPackage(source, reader) {
  const { root, cleanup } = unpack(source);
  try {
    return reader(root);
  } finally {
    cleanup();
  }
}
const read = readPackage(phosphor, readPhosphor);
const brandRead = readPackage(simpleIcons, readBrands);
for (const [name, icon] of Object.entries(phosphorBrands)) {
  if (!read.icons[icon]) fail(`${name}: no Phosphor icon ${icon}`);
  brandRead.icons[name] = { fill: read.icons[icon].fill };
}
for (const [name, d] of Object.entries(customBrands)) {
  brandRead.icons[name] = { fill: [{ d: scaledAbsolute(d, grid / 24, name), role: "main", opacity: 1 }] };
}
const icons = { ...read.icons };
for (const [name, glyph] of Object.entries({ ...glyphs, ...brandRead.icons })) {
  if (icons[name]) fail(`${name} is already a Phosphor icon`);
  for (const { role } of glyph.fill) if (!roles.includes(role)) fail(`${name}: unknown role ${role}`);
  icons[name] = glyph;
}
const names = Object.keys(icons).sort();
const license = `Phosphor Icons ${phosphor.version} (npm @phosphor-icons/core), MIT, see docs/icons/PHOSPHOR-LICENSE.txt. ` +
  `The brand.anthropic, brand.claude, brand.cursor, brand.deepseek and brand.gemini logos are from Simple Icons ${simpleIcons.version} (npm simple-icons), ` +
  "CC0 1.0, see docs/icons/SIMPLE-ICONS-LICENSE.md; brand.openai is Phosphor's open-ai-logo; brand.grok is xAI's Grok mark. The logos are trademarks of their owners. " +
  "The weather.* glyphs are drawn for Orbit, MIT, see LICENSE.";
const iconsJSON = [
  "{",
  `  "version": 1,`,
  `  "grid": ${grid},`,
  `  "license": ${JSON.stringify(license)},`,
  `  "icons": {`,
  names.map((name) => `    ${JSON.stringify(name)}: ${JSON.stringify(icons[name])}`).join(",\n"),
  "  }",
  "}",
  "",
].join("\n");
JSON.parse(iconsJSON);

const phosphorNames = Object.keys(read.icons).sort().join(" ");
const glyphNames = [...Object.keys(glyphs), ...Object.keys(brandRead.icons)].sort();
const squareScales = Object.fromEntries(Object.keys(glyphs).sort().flatMap((name) => {
  const [x0, y0, x1, y1] = inkBox(glyphs[name].fill);
  const scale = Math.min(1, ...[128 - x0, x1 - 128, 128 - y0, y1 - 128].map((reach) => 128 / reach));
  return scale < 1 ? [[name, Math.floor(scale * 1e4) / 1e4]] : [];
}));
const generated = "Generated from docs/icons/icons.json by scripts/generate-icons.mjs. Do not edit.";
const swift = `// ${generated}
extension MiniAppIcons {
    static let weights: [String] = ${JSON.stringify(weights).replace(/,/g, ", ")}
    static let roles: [String] = ${JSON.stringify(roles).replace(/,/g, ", ")}
    static let glyphNames: Set<String> = [
${glyphNames.map((name) => `        ${JSON.stringify(name)},`).join("\n")}
    ]
    static let phosphorNames = Set("${phosphorNames}".split(separator: " ").map(String.init))
    static let squareScales: [String: Double] = [
${Object.entries(squareScales).map(([name, scale]) => `        ${JSON.stringify(name)}: ${scale},`).join("\n")}
    ]
}
`;
const typescript = `// ${generated}
export const glyphNames: ReadonlySet<string> = new Set(${JSON.stringify(glyphNames)});
export const phosphorNames: ReadonlySet<string> = new Set("${phosphorNames}".split(" "));
export const squareScales: Readonly<Record<string, number>> = ${JSON.stringify(squareScales)};
`;

const outputs = [
  ["docs/icons/icons.json", iconsJSON],
  ["docs/icons/PHOSPHOR-LICENSE.txt", read.license],
  ["docs/icons/SIMPLE-ICONS-LICENSE.md", brandRead.license],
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
