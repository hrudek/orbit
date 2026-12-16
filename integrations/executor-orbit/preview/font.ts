import { unzlibSync } from "fflate";
import inter from "./inter.json" with { type: "json" };

const weights: Record<string, keyof typeof inter> = {
  ultraLight: "Thin", thin: "ExtraLight", light: "Light", regular: "Regular", medium: "Medium",
  semibold: "SemiBold", bold: "Bold", heavy: "ExtraBold", black: "Black",
};
// Point sizes per text style at the default (Large) and the largest non-accessibility (xxxLarge)
// Dynamic Type category, from Apple's Human Interface Guidelines. Large styles grow less.
const sizes = {
  large: {
    largeTitle: 34, title: 28, title2: 22, title3: 20, headline: 17, subheadline: 15,
    body: 17, callout: 16, footnote: 13, caption: 12, caption2: 11,
  },
  xxxLarge: {
    largeTitle: 40, title: 34, title2: 28, title3: 26, headline: 23, subheadline: 21,
    body: 23, callout: 22, footnote: 19, caption: 18, caption2: 17,
  },
} satisfies Record<string, Record<string, number>>;
export type Category = keyof typeof sizes;
export type Font = { size: number; weight: string; design?: string; monospacedDigit?: boolean };
export type TextOptions = Partial<Font> & {
  type: string; style?: string; minScale?: number; lineLimit?: number;
};

export function decompress(value: string) {
  const bytes = Uint8Array.from(atob(value), c => c.charCodeAt(0));
  return JSON.parse(new TextDecoder().decode(unzlibSync(bytes)));
}

const outlines = new Map<string, Record<string, string>>();
export function glyphs(font: Font) {
  const face = inter[weights[font.weight]];
  if (!outlines.has(font.weight)) outlines.set(font.weight, decompress(face.paths));
  return { paths: outlines.get(font.weight)!, scale: font.size / face.em };
}

export function advance(font: Font, c: string) {
  const face = inter[weights[font.weight]];
  const widths: Record<string, number> = face.widths;
  const mono = font.design === "monospaced" || (font.monospacedDigit && /\d/.test(c));
  const units = mono ? widths["0"] : widths[c] ?? (c.codePointAt(0)! > 0x2fff ? face.em : widths["?"]);
  return units * font.size / face.em;
}

export function width(font: Font, text: string) {
  let total = 0;
  for (const c of text) total += advance(font, c);
  return total;
}

export function pointSize(node: TextOptions, category: Category) {
  const table: Record<string, number> = sizes[category];
  return node.size ?? table[node.style ?? (node.type === "number" ? "title" : "body")] ?? table.body;
}

function wrap(font: Font, text: string, available: number) {
  const lines: string[] = [];
  for (const paragraph of text.split("\n")) {
    let line = "", used = 0;
    for (const word of paragraph.split(/(\s+)/)) {
      if (used && used + width(font, word) > available && word.trim()) {
        lines.push(line.trimEnd());
        line = "";
        used = 0;
      }
      for (const c of word) {
        const w = advance(font, c);
        if (used && used + w > available) {
          if (!c.trim()) continue;
          lines.push(line);
          line = "";
          used = 0;
        }
        line += c;
        used += w;
      }
    }
    lines.push(line);
  }
  return lines;
}

export function fit(node: TextOptions, text: string, w: number, h: number, category: Category) {
  const number = node.type === "number";
  const size = pointSize(node, category);
  const font: Font = {
    size, design: node.design, monospacedDigit: node.monospacedDigit ?? number,
    weight: node.weight ?? (number || (!node.size && node.style === "headline") ? "semibold" : "regular"),
  };
  const limit = node.lineLimit ?? (number ? 1 : Infinity);
  const minScale = node.minScale ?? (number ? 0.5 : 1);
  const paragraphs = text.split("\n");
  const widest = (lines: string[], f = font) => lines.reduce((max, line) => Math.max(max, width(f, line)), 0);
  const natural = widest(paragraphs);
  // Smaller type fits more lines into the same height, so the capacity follows the scale.
  const capacityAt = (factor: number) => Math.min(limit, Math.max(1, Math.floor(h / (size * factor * 1.2) + 1e-6)));
  const linesAt = (factor: number) => {
    const scaled = { ...font, size: size * factor };
    return capacityAt(factor) === 1 ? paragraphs : wrap(scaled, text, w);
  };
  const fits = (factor: number) => {
    const lines = linesAt(factor);
    return lines.length <= capacityAt(factor) && widest(lines, { ...font, size: size * factor }) <= w + 0.01;
  };
  let scale = 1;
  if (minScale < 1 && !fits(1)) {
    if (!fits(minScale)) scale = minScale;
    else {
      let low = minScale, high = 1;
      for (let i = 0; i < 12; i++) {
        const mid = (low + high) / 2;
        if (fits(mid)) low = mid;
        else high = mid;
      }
      // A single line scales to fit the width exactly, like minimumScaleFactor.
      const exact = w / natural;
      scale = exact >= low - 1e-3 && exact < 1 && fits(exact) ? exact : low;
    }
  }
  font.size *= scale;
  const capacity = capacityAt(scale);
  const lineHeight = font.size * 1.2;
  const all = linesAt(scale);
  const lines = all.slice(0, capacity);
  const last = lines.length - 1;
  const truncated = all.length > capacity || lines.some(line => width(font, line) > w + 0.01);
  if (truncated) {
    const chars = Array.from(lines[last]);
    let used = width(font, lines[last]) + advance(font, "…");
    while (chars.length && used > w) used -= advance(font, chars.pop()!);
    lines[last] = used <= w ? chars.join("").trimEnd() + "…" : "";
  }
  const measured = widest(lines);
  return { font, text, lines, lineHeight, natural, truncated, minScale, scale,
    w: truncated ? Math.min(w, natural) : measured, h: lines.length * lineHeight };
}
