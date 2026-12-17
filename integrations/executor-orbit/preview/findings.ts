import { ascent } from "./font.js";
import type { Box, Rect } from "./layout.js";
import { mix, type RGB } from "./raster.js";

export type Finding = {
  rule: string; path: string; severity: "warning" | "info";
  [field: string]: string | number;
};

// A partial image (draw-budget) and a summary of what the cap omitted always come first.
export function limit(findings: Finding[], count = 40, length = 120): Finding[] {
  // Only the widget's own text is cut; paths and references stay whole so they still point at the component.
  const cut = (key: string, value: unknown) =>
    (key === "text" || key === "rendered") && typeof value === "string" && value.length > length ? value.slice(0, length) + "…" : value;
  const pinned = findings.filter(f => f.rule === "draw-budget");
  const rest = findings.filter(f => f.rule !== "draw-budget");
  const omitted = rest.slice(count);
  const byRule: Record<string, number> = {};
  for (const f of omitted) byRule[f.rule] = (byRule[f.rule] ?? 0) + 1;
  const summary: Finding[] = omitted.length ? [{
    rule: "more-findings", severity: omitted.some(f => f.severity === "warning") ? "warning" : "info", path: "widgets",
    omitted: omitted.length, rules: Object.entries(byRule).map(([rule, n]) => rule + " ×" + n).join(", "),
  }] : [];
  const kept = rest.slice(0, count).map(f => Object.fromEntries(Object.entries(f).map(([k, v]) => [k, cut(k, v)])) as Finding);
  return [...pinned, ...summary, ...kept];
}

export function place(box: Box, x: number, y: number): Box {
  const left = x + box.x + (box.node.offset?.x ?? 0);
  const top = y + box.y + (box.node.offset?.y ?? 0);
  const content = { ...box.content, x: left + box.content.x, y: top + box.content.y };
  return { ...box, x: left, y: top, content, children: box.children.map(c => place(c, content.x, content.y)) };
}

function luminance(rgb: RGB) {
  const [r, g, b] = rgb.map(n => n / 255).map(n => n <= 0.04045 ? n / 12.92 : ((n + 0.055) / 1.055) ** 2.4);
  return 0.2126 * r + 0.7152 * g + 0.0722 * b;
}
export function contrast(background: RGB, foreground: RGB, opacity: number) {
  const a = luminance(background), b = luminance(mix(background, foreground, opacity));
  return (Math.max(a, b) + 0.05) / (Math.min(a, b) + 0.05);
}

export function truncation(box: Box, dynamicType = "large"): Finding {
  const run = box.text!;
  return {
    rule: "text-truncated", severity: "warning", path: box.path, text: run.text, rendered: run.lines.join("\n"),
    available: run.w, required: run.natural, minScale: run.minScale, scale: run.scale, dynamicType,
  };
}

function baseline(box: Box) {
  const text = box.text;
  return box.content.y + (text ? text.font.size * ascent : box.content.h / 2);
}

function signature(box: Box): string {
  const { type, style, size, weight, design } = box.node;
  return [type, style, size, weight, design].join(":") + "(" + box.children.map(signature).join(",") + ")";
}

function checkRows(children: Box[], findings: Finding[]) {
  const groups = new Map<string, Box[]>();
  for (const column of children.filter(c => c.node.type === "vstack" && c.children.length > 1)) {
    const key = signature(column);
    groups.set(key, [...groups.get(key) ?? [], column]);
  }
  const leaves = (box: Box): Box[] => box.node.type === "spacer" ? [] : box.children.length ? box.children.flatMap(leaves) : [box];
  for (const [first, ...columns] of groups.values()) {
    if (columns.length < 2) continue;
    const reference = leaves(first);
    for (const column of columns) leaves(column).forEach((row, i) => {
      const ref = reference[i];
      const delta = Math.abs(baseline(ref) - baseline(row));
      if (delta > 1 || Math.abs(ref.h - row.h) > 1) findings.push({
        rule: "misaligned-row", path: row.path, severity: "warning", reference: ref.path,
        height: row.h, referenceHeight: ref.h, baseline: baseline(row), referenceBaseline: baseline(ref),
      });
    });
  }
}

const inkRect = ({ content: c, ink: i }: Box): Rect => i ? { x: c.x + i.x, y: c.y + i.y, w: i.w, h: i.h } : c;

export function painted(box: Box): Rect {
  const r = box.content;
  if (box.node.type !== "shape" || box.node.shape !== "circle") return r;
  const side = Math.min(r.w, r.h);
  return { x: r.x + (r.w - side) / 2, y: r.y + (r.h - side) / 2, w: side, h: side };
}

// The background, and what a leaf or gauge draws: a glyph's ink, a circle's square, else its content.
function own(box: Box): Rect[] {
  const rects: Rect[] = box.node.background ? [box] : [];
  if (!box.children.length || box.node.type === "gauge") rects.push(box.ink ? inkRect(box) : painted(box));
  return rects.filter(r => r.w > 0 && r.h > 0);
}

function ink(box: Box): Rect[] {
  if (box.node.type === "spacer" || box.node.opacity === 0) return [];
  return [...own(box), ...box.children.flatMap(ink)];
}

function overlaps(node: Box["node"], visible: Box[], findings: Finding[]) {
  const axis = node.type === "hstack" ? "x" : "y";
  const extent = axis === "x" ? "w" : "h";
  // Negative spacing overlaps neighbours on purpose, by up to that amount along the stack.
  const allowed = Math.max(0, -(node.spacing ?? 0)) + 0.5;
  const drawn = visible.map(ink);
  visible.forEach((child, i) => {
    for (let j = i + 1; j < visible.length; j++) {
      let worst: { width: number; height: number } | undefined;
      for (const a of drawn[i]) for (const b of drawn[j]) {
        const width = Math.min(a.x + a.w, b.x + b.w) - Math.max(a.x, b.x);
        const height = Math.min(a.y + a.h, b.y + b.h) - Math.max(a.y, b.y);
        if (width <= 0.5 || height <= 0.5) continue;
        const along = axis === "x" ? width : height;
        const intended = j === i + 1 && along <= allowed && along < Math.min(a[extent], b[extent]);
        if (!intended && (!worst || width * height > worst.width * worst.height)) worst = { width, height };
      }
      if (worst) findings.push({ rule: "sibling-overlap", severity: "warning", path: child.path, sibling: visible[j].path, ...worst });
    }
  });
}

const blank = (box: Box) => box.text !== undefined && !box.text.text.trim();

function texts(box: Box): Box[] {
  if (box.node.opacity === 0 || blank(box)) return [];
  return box.text ? [box] : box.children.flatMap(texts);
}

const wordCharacter = /[\p{L}\p{N}]/u;
function joined(row: Box, a: Box, b: Box) {
  if (row.node.spacing !== 0 || !a.text || !b.text) return false;
  if (row.children.indexOf(b) !== row.children.indexOf(a) + 1 || [a, b].some(c => /\.item\[\d+\]$/.test(c.path))) return false;
  return !wordCharacter.test(a.text.text.at(-1)!) || !wordCharacter.test(b.text.text[0]);
}

function crowded(row: Box, findings: Finding[]) {
  const content = row.children.filter(c => c.node.opacity !== 0 && c.node.type !== "spacer" && !blank(c));
  for (let i = 0; i + 1 < content.length; i++) {
    if (joined(row, content[i], content[i + 1])) continue;
    let worst: { box: Box; next: Box; gap: number } | undefined;
    for (const a of texts(content[i])) for (const b of texts(content[i + 1])) {
      const lines = Math.min(a.content.y + a.content.h, b.content.y + b.content.h) - Math.max(a.content.y, b.content.y);
      const gap = b.content.x - (a.content.x + a.content.w);
      if (lines > Math.min(a.content.h, b.content.h) / 2 && gap > -0.5 && gap < 2 && (!worst || gap < worst.gap)) worst = { box: a, next: b, gap };
    }
    if (worst) findings.push({ rule: "text-crowded", severity: "warning", path: worst.box.path, sibling: worst.next.path, gap: worst.gap, minimum: 2 });
  }
}

function hidden(layers: Box[], findings: Finding[]) {
  const covers = layers.map(layer => {
    const { node } = layer, opaque = (node.opacity ?? 1) === 1;
    if (opaque && node.type === "shape" && node.shape === "rectangle") return painted(layer);
    if (opaque && node.background && !node.cornerRadius) return layer as Rect;
  });
  const within = (r: Rect, c: Rect) => r.x >= c.x - 0.01 && r.y >= c.y - 0.01 && r.x + r.w <= c.x + c.w + 0.01 && r.y + r.h <= c.y + c.h + 0.01;
  layers.forEach((layer, i) => {
    const marks = ink(layer);
    const cover = covers.slice(i + 1).find(c => c && marks.length && marks.every(r => within(r, c)));
    if (cover) findings.push({ rule: "hidden-content", severity: "warning", path: layer.path });
  });
}

export function geometry(box: Box, bounds: Rect, findings: Finding[]) {
  const { node, content: r, path } = box;
  if (node.type === "spacer" || node.opacity === 0) return;
  const warn = (rule: string, fields: Record<string, number | string>) =>
    findings.push({ rule, severity: "warning", path, ...fields });
  if (box.text) {
    if (box.text.truncated) findings.push(truncation(box));
    if (box.text.font.size < 11) warn("tiny-text", { size: box.text.font.size, minimum: 11 });
    const { scale, font } = box.text;
    if (scale < 0.999) findings.push({
      rule: "text-scaled", severity: scale < 0.9 ? "warning" : "info", path,
      size: font.size, requested: font.size / scale, scale,
    });
  }
  if (node.type === "symbol") findings.push({ rule: "sf-symbol-approximate", path, severity: "info", width: r.w, height: r.h });
  const rects = own(box);
  if (rects.length) {
    const left = Math.max(0, ...rects.map(rect => -rect.x)), top = Math.max(0, ...rects.map(rect => -rect.y));
    const right = Math.max(0, ...rects.map(rect => rect.x + rect.w - bounds.w));
    const bottom = Math.max(0, ...rects.map(rect => rect.y + rect.h - bounds.h));
    if (Math.max(left, right, top, bottom) > 0.01) warn("widget-overflow", { left, top, right, bottom });
  }
  const visible = box.children.filter(c => c.node.type !== "spacer" && c.node.opacity !== 0);
  if (node.type === "zstack") hidden(visible, findings);
  if (node.type === "hstack") {
    checkRows(visible, findings);
    crowded(box, findings);
  }
  if (node.type === "hstack" || node.type === "vstack") overlaps(node, visible, findings);
  for (const c of visible) geometry(c, bounds, findings);
}
