import { assemblePackage } from "../package.js";
import { validateManifest, type Issue } from "../validate.js";
import { format, samples, template, type Data } from "./data.js";
import { draw } from "./draw.js";
import { geometry, place, truncation, type Finding } from "./findings.js";
import { layout, selected, type Box, type Fill, type Node } from "./layout.js";

export const sizes = {
  systemSmall: [170, 170], systemMedium: [364, 170], systemLarge: [364, 382],
  accessoryCircular: [76, 76], accessoryRectangular: [172, 76], accessoryInline: [257, 26],
};
type Family = keyof typeof sizes;
type Manifest = {
  tint: string; name: string; symbol: string; state?: Parameters<typeof samples>[0];
  widgets: Partial<Record<Family, Node>> & { background?: Fill | { wallpaper: true; fallback?: Fill } };
};

function inline(node: Node, data: Data): Node {
  let symbol: string | undefined;
  const labels: string[] = [];
  function collect(n: Node) {
    if (n.type === "symbol") symbol ??= n.name;
    if (n.type === "text") labels.push(template(data, n.text!));
    if (n.type === "number") labels.push(format(data, n.value!, n.format));
    if (n.type === "switch") {
      const { child } = selected(n, data);
      if (child) collect(child);
    }
    n.children?.forEach(collect);
  }
  collect(node);
  const text = labels.join(" ").replace(/[{}]/g, c => c + c);
  const label = { type: "text", text, lineLimit: 1 };
  return symbol ? { type: "hstack", spacing: 4, children: [{ type: "symbol", name: symbol }, label] } : label;
}

function source(manifest: Manifest, family: Family, data: Data) {
  const { widgets, symbol, name } = manifest;
  let key = family;
  if (key === "systemLarge" && !widgets[key]) key = "systemMedium";
  if (key === "systemMedium" && !widgets[key]) key = "systemSmall";
  const children: Node[] = [{ type: "symbol", name: symbol, style: "title2", color: "tint" }];
  if (family.startsWith("system") || family === "accessoryInline") children.push({
    type: "text", text: name.replace(/[{}]/g, c => c + c), style: "headline",
  });
  const node = widgets[key] ?? { type: "vstack", spacing: 4, children };
  return { path: "widgets." + (widgets[key] ? key : family), node: family === "accessoryInline" ? inline(node, data) : node };
}

export function render(manifest: Manifest, family: Family, data: Data) {
  const [width, height] = sizes[family];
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
  const image = draw(root, bounds, fill, manifest.tint, data, findings, accessory, family === "accessoryCircular");
  return { family, width, height, image, findings };
}

export const limits = { depth: 12, nodes: 400 };
function oversized(manifest: unknown): Issue | undefined {
  const widgets = (manifest as { widgets?: unknown } | null)?.widgets;
  if (!widgets || typeof widgets !== "object") return;
  for (const [family, root] of Object.entries(widgets)) {
    const pending: [unknown, string, number][] = [[root, "widgets." + family, 1]];
    let nodes = 0;
    while (pending.length) {
      const [node, path, depth] = pending.pop()!;
      if (!node || typeof node !== "object") continue;
      if (depth > limits.depth) return { path, message: `nests deeper than ${limits.depth} levels; flatten the layout` };
      if (++nodes > limits.nodes) return { path: "widgets." + family, message: `has more than ${limits.nodes} components` };
      const { children, cases, default: fallback } = node as Node;
      if (Array.isArray(children)) children.forEach((c, i) => pending.push([c, `${path}.children[${i}]`, depth + 1]));
      if (cases && typeof cases === "object") for (const [k, c] of Object.entries(cases)) pending.push([c, `${path}.cases.${k}`, depth + 1]);
      if (fallback) pending.push([fallback, path + ".default", depth + 1]);
    }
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

type Input = { files?: unknown; manifest?: unknown; data?: unknown; families?: readonly string[]; now?: string; locale?: string };
export function preview({ files, manifest, data, families, now, locale }: Input) {
  const issues: Issue[] = [];
  const previews: ReturnType<typeof render>[] = [];
  const tooLarge = oversized(files === undefined ? manifest : packaged(files));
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
  if (now !== undefined && !Number.isFinite(Date.parse(now))) issues.push({ path: "now", message: "expected an ISO date" });
  if (locale !== undefined) {
    try {
      new Intl.Locale(locale);
    } catch {
      issues.push({ path: "locale", message: "expected a BCP 47 locale such as de-DE" });
    }
  }
  if (families?.some(f => !Object.hasOwn(sizes, f))) issues.push({ path: "families", message: "unknown widget family" });
  if (issues.length === 0) {
    const app = manifest as Manifest;
    const values = samples(app.state, data as Data, now, locale);
    for (const family of Object.keys(sizes) as Family[]) {
      if (families ? families.includes(family) : app.widgets[family]) previews.push(render(app, family, values));
    }
  }
  return { issues, previews };
}
