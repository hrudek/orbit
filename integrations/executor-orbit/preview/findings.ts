import type { Box, Rect } from "./layout.js";
import { mix, type RGB } from "./raster.js";

export type Finding = {
  rule: string; path: string; severity: "warning" | "info";
  [field: string]: string | number;
};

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

export function truncation(box: Box, scale = 1): Finding {
  const run = box.text!;
  return {
    rule: "text-truncated", severity: "warning", path: box.path, text: run.text, rendered: run.lines.join("\n"),
    available: run.w, required: run.natural, minScale: run.minScale, scale: run.scale, dynamicTypeScale: scale,
  };
}

function baseline(box: Box) {
  const text = box.text;
  return box.content.y + (text ? text.lineHeight / 2 + text.font.size * 0.36 : box.content.h / 2);
}

function sameStructure(a: Box, b: Box): boolean {
  return a.node.type === b.node.type && a.children.length === b.children.length &&
    a.children.every((child, i) => sameStructure(child, b.children[i]));
}

function checkRows(children: Box[], findings: Finding[]) {
  const columns = children.filter(c => c.node.type === "vstack" && c.children.length > 1);
  const first = columns[0];
  for (const column of columns.slice(1)) {
    if (!sameStructure(column, first)) continue;
    column.children.forEach((row, i) => {
      const ref = first.children[i];
      const delta = Math.abs(baseline(ref) - baseline(row));
      if (delta > 1 || Math.abs(ref.h - row.h) > 1) findings.push({
        rule: "misaligned-row", path: row.path, severity: "warning", reference: ref.path,
        height: row.h, referenceHeight: ref.h, baseline: baseline(row), referenceBaseline: baseline(ref),
      });
    });
  }
}

export function geometry(box: Box, bounds: Rect, findings: Finding[]) {
  const { node, content: r, path } = box;
  if (node.type === "spacer" || node.opacity === 0) return;
  const warn = (rule: string, fields: Record<string, number | string>) =>
    findings.push({ rule, severity: "warning", path, ...fields });
  if (box.text) {
    if (box.text.truncated) findings.push(truncation(box));
    if (box.text.font.size < 11) warn("tiny-text", { size: box.text.font.size, minimum: 11 });
  }
  if (node.type === "symbol") findings.push({ rule: "sf-symbol-approximate", path, severity: "info", width: r.w, height: r.h });
  if (!box.children.length || node.background) {
    const rect = node.background ? box : r;
    const left = Math.max(0, -rect.x), top = Math.max(0, -rect.y);
    const right = Math.max(0, rect.x + rect.w - bounds.w), bottom = Math.max(0, rect.y + rect.h - bounds.h);
    if (Math.max(left, right, top, bottom) > 0.01) warn("widget-overflow", { left, top, right, bottom });
  }
  const visible = box.children.filter(c => c.node.type !== "spacer" && c.node.opacity !== 0);
  if (node.type === "hstack") checkRows(visible, findings);
  if (node.type === "hstack" || node.type === "vstack") {
    visible.forEach((child, i) => {
      const a = child.node.background ? child : child.content;
      for (const sibling of visible.slice(i + 1)) {
        const b = sibling.node.background ? sibling : sibling.content;
        const width = Math.min(a.x + a.w, b.x + b.w) - Math.max(a.x, b.x);
        const height = Math.min(a.y + a.h, b.y + b.h) - Math.max(a.y, b.y);
        if (width > 0.5 && height > 0.5) findings.push({
          rule: "sibling-overlap", severity: "warning", path: child.path, sibling: sibling.path, width, height,
        });
      }
    });
  }
  for (const c of visible) geometry(c, bounds, findings);
}
