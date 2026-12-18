import { assemblePackage } from "../package.js";
import { oversized, validateManifest, type Issue } from "../validate.js";
import { formatOperand, samples, shown, template, withIndex, type Data } from "./data.js";
import { draw } from "./draw.js";
import { geometry, limit, place, truncation, type Finding } from "./findings.js";
import { layout, repeatCount, selected, type Box, type Fill, type Node } from "./layout.js";

// Extra large portrait is SpringBoard's 4 × 6 cell grid: one large widget plus another two rows of cells.
export const sizes = {
  systemSmall: [170, 170], systemMedium: [364, 170], systemLarge: [364, 382], systemExtraLargePortrait: [364, 594],
  accessoryCircular: [76, 76], accessoryRectangular: [172, 76], accessoryInline: [257, 26],
};
type Family = keyof typeof sizes;
// Widget sizes on 6.1-inch iPhones (393 pt wide); the inline line keeps the max width.
const standard: Partial<Record<Family, number[]>> = {
  systemSmall: [158, 158], systemMedium: [338, 158], systemLarge: [338, 354], systemExtraLargePortrait: [338, 550],
  accessoryCircular: [72, 72], accessoryRectangular: [160, 72],
};
// iPhone Duo, inner and outer display (SpringBoard's grid for both): the inner display lays widgets out at these
// sizes and scales them up 1.2 times. Lock Screen sizes as on the 6.1-inch phones.
const duo: Partial<Record<Family, number[]>> = {
  ...standard, systemMedium: [334, 158], systemLarge: [334, 354], systemExtraLargePortrait: [334, 550],
};
export const devices = {
  max: sizes, standard: { ...sizes, ...standard } as typeof sizes, duo: { ...sizes, ...duo } as typeof sizes,
};
type Device = keyof typeof devices;
type Manifest = {
  tint: string; name: string; symbol: string; state?: Parameters<typeof samples>[0]; queries?: Record<string, unknown>;
  widgets: Partial<Record<Family, Node>> & { background?: Fill | { wallpaper: true; fallback?: Fill } };
};

function inline(node: Node, data: Data): Node {
  let symbol: string | undefined;
  const labels: string[] = [];
  function collect(n: Node, data: Data) {
    if (!shown(data, n.when)) return;
    if (n.type === "symbol") symbol ??= n.name;
    if (n.type === "text") labels.push(template(data, n.text!));
    if (n.type === "number") labels.push(formatOperand(data, n.value, n.format));
    if (n.type === "switch") {
      const { child } = selected(n, data);
      if (child) collect(child, data);
    }
    if (n.type === "repeat") for (let i = 0; i < repeatCount(n, data); i++) collect(n.item!, withIndex(data, i));
    n.children?.forEach((child) => collect(child, data));
  }
  collect(node, data);
  const text = labels.join(" ").replace(/[{}]/g, c => c + c);
  const label = { type: "text", text, lineLimit: 1 };
  return symbol ? { type: "hstack", spacing: 4, children: [{ type: "symbol", name: symbol }, label] } : label;
}

export function source(manifest: Manifest, family: Family, data: Data) {
  const { widgets, symbol, name } = manifest;
  let key = family;
  if (key === "systemExtraLargePortrait" && !widgets[key]) key = "systemLarge";
  if (key === "systemLarge" && !widgets[key]) key = "systemMedium";
  if (key === "systemMedium" && !widgets[key]) key = "systemSmall";
  const children: Node[] = [{ type: "symbol", name: symbol, style: "title2", color: "tint" }];
  if (family.startsWith("system") || family === "accessoryInline") children.push({
    type: "text", text: name.replace(/[{}]/g, c => c + c), style: "headline",
  });
  const node = widgets[key] ?? { type: "vstack", spacing: 4, children };
  return { path: "widgets." + (widgets[key] ? key : family), node: family === "accessoryInline" ? inline(node, data) : node };
}

export function render(manifest: Manifest, family: Family, data: Data, device: Device = "max") {
  const [width, height] = devices[device][family];
  const accessory = family.startsWith("accessory");
  const inset = accessory ? 0 : 16;
  const bounds = { x: 0, y: 0, w: width, h: height };
  const proposal = { w: width - 2 * inset, h: height - 2 * inset };
  const { path, node } = source(manifest, family, data);
  const root = place(layout(node, path, data, proposal), inset, inset);
  const findings: Finding[] = [];
  geometry(root, bounds, findings);
  // Larger type also squeezes fixed-size siblings, so every text that is cut only there is reported.
  function checkDynamicType(box: Box) {
    if (box.node.opacity === 0) return;
    if (box.text?.truncated && !findings.some(f => f.path === box.path && f.rule === "text-truncated")) {
      findings.push(truncation(box, "xxxLarge"));
    }
    box.children.forEach(checkDynamicType);
  }
  checkDynamicType(layout(node, path, data, proposal, "xxxLarge"));
  const bg = manifest.widgets.background;
  const fill = typeof bg === "object" && "wallpaper" in bg ? bg.fallback : bg;
  const image = draw(root, bounds, fill, manifest.tint, findings, accessory, family === "accessoryCircular");
  return { family, width, height, image, findings: limit(findings) };
}

function oversizedWidgets(manifest: unknown): Issue | undefined {
  const widgets = (manifest as { widgets?: unknown } | null)?.widgets;
  if (!widgets || typeof widgets !== "object") return;
  for (const [family, root] of Object.entries(widgets)) {
    if (family === "background") continue;
    const issue = oversized(root, "widgets." + family, true);
    if (issue) return issue;
  }
}
function packaged(files: unknown) {
  if (!Array.isArray(files)) return;
  const content = files.find(f => f?.path === "orbit.json")?.content;
  try {
    return typeof content === "string" ? JSON.parse(content)?.manifest : undefined;
  } catch {
    return undefined;
  }
}

type Input = {
  files?: unknown; manifest?: unknown; data?: unknown; families?: unknown; now?: string; locale?: string; device?: string;
};
export function preview({ files, manifest, data, families, now, locale, device = "max" }: Input) {
  const issues: Issue[] = [];
  const previews: ReturnType<typeof render>[] = [];
  const tooLarge = oversizedWidgets(files === undefined ? manifest : packaged(files));
  if (tooLarge) issues.push(tooLarge);
  else if ((files === undefined) === (manifest === undefined)) issues.push({ path: "manifest", message: "pass either files or manifest" });
  else if (files !== undefined) {
    const pkg = assemblePackage(files);
    issues.push(...pkg.issues);
    manifest = pkg.manifest;
  } else issues.push(...validateManifest(manifest));
  if (data !== undefined && (!data || typeof data !== "object" || Array.isArray(data) ||
      Object.values(data).some(v => v !== null && typeof v !== "string" && !Number.isFinite(v)))) {
    issues.push({ path: "data", message: "expected a map of keys to strings, numbers or null" });
  }
  if (now !== undefined && !(/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}/.test(now) && Number.isFinite(Date.parse(now)))) {
    issues.push({ path: "now", message: "expected an ISO 8601 date and time such as 2026-12-16T16:05:00+01:00" });
  }
  if (locale !== undefined) {
    try {
      new Intl.Locale(locale);
    } catch {
      issues.push({ path: "locale", message: "expected a BCP 47 locale such as de-DE" });
    }
  }
  const wanted = Array.isArray(families) ? families as unknown[] : undefined;
  if (families != null && !wanted?.every(f => typeof f === "string")) {
    issues.push({ path: "families", message: "expected an array of widget families or null" });
  } else if (wanted?.some(f => !Object.hasOwn(sizes, f as string))) issues.push({ path: "families", message: "unknown widget family" });
  if (!Object.hasOwn(devices, device)) issues.push({ path: "device", message: "expected max, standard or duo" });
  if (issues.length === 0) {
    const app = manifest as Manifest;
    const values = samples(app.state, data as Data, now, locale, app.queries);
    for (const family of Object.keys(sizes) as Family[]) {
      if (wanted ? wanted.includes(family) : app.widgets[family]) previews.push(render(app, family, values, device as Device));
    }
    if (!previews.length) issues.push(wanted
      ? { path: "families", message: "is empty; pass null to preview the declared families" }
      : { path: files === undefined ? "widgets" : "manifest.widgets", message: "declares no widget family to preview" });
  }
  return { issues, previews };
}
