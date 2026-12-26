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
// SF Pro's line height and baseline per point (hhea ascender 1950 + descender 494 over 2048 units), which
// sets text frames on the device; Inter only draws the glyphs.
export const lineSpacing = 2444 / 2048;
export const ascent = 1950 / 2048;
// From 20 pt SF Pro uses its Display cut, so Inter's capitals (1490 units) are drawn at its cap height
// (1443 units); smaller Text-cut glyphs measured as tall as Inter's.
export const glyphHeight = (size: number) => size < 20 ? 1 : 1443 / 1490;
// Text frames round up to whole device pixels (3x).
const pixels = (n: number) => Math.ceil(n * 3 - 1e-6) / 3;
export type Font = { size: number; weight: string; design?: string; monospacedDigit?: boolean; tracking?: number };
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

// SF Pro advances of digits and separators in 1/2048 em (regular, semibold, rounded semibold; "#" is the
// tabular digit), measured with test/probes/*digits* in a widget render at 13 pt (Text cut) and
// 28 pt (Display cut, from 20 pt). Other weights extrapolate along regular → semibold.
type Measured = Record<string, [number, number, number]>;
const textCut: Measured = {
  "0": [1281, 1350, 1386], "1": [940, 1003, 1040], "2": [1229, 1276, 1292], "3": [1276, 1329, 1344],
  "4": [1308, 1365, 1376], "5": [1255, 1313, 1334], "6": [1297, 1355, 1365], "7": [1192, 1239, 1234],
  "8": [1297, 1371, 1381], "9": [1297, 1355, 1371], ":": [599, 667, 635], ".": [599, 667, 635],
  ",": [599, 667, 635], "#": [1281, 1334, 1376],
};
const displayCut: Measured = {
  "0": [1274, 1335, 1335], "1": [939, 987, 987], "2": [1189, 1237, 1237], "3": [1243, 1292, 1292],
  "4": [1268, 1323, 1323], "5": [1231, 1280, 1280], "6": [1292, 1341, 1310], "7": [1152, 1182, 1182],
  "8": [1262, 1323, 1323], "9": [1292, 1341, 1317], ":": [469, 506, 579], ".": [469, 506, 579],
  ",": [469, 506, 579], "#": [1268, 1323, 1323],
};
const weightSteps: Record<string, number> = {
  ultraLight: -1.5, thin: -1, light: -0.5, regular: 0, medium: 0.5, semibold: 1, bold: 1.5, heavy: 2, black: 2.5,
};
function systemAdvance(font: Font, key: string) {
  const row = (font.size < 20 ? textCut : displayCut)[key];
  if (!row) return undefined;
  const units = row[0] + weightSteps[font.weight] * (row[1] - row[0]);
  return (font.design === "rounded" ? units * row[2] / row[1] : units) * font.size / 2048;
}

export function interAdvance(font: Font, c: string) {
  const face = inter[weights[font.weight]];
  const widths: Record<string, number> = face.widths;
  return (widths[c] ?? (c.codePointAt(0)! > 0x2fff ? face.em : widths["?"])) * font.size / face.em;
}

export function advance(font: Font, c: string) {
  const digit = /\d/.test(c);
  if (font.design !== "monospaced") {
    const system = systemAdvance(font, font.monospacedDigit && digit ? "#" : c);
    if (system !== undefined) return system;
  }
  const mono = font.design === "monospaced" || (font.monospacedDigit && digit);
  return interAdvance(font, mono ? "0" : c);
}

export const step = (font: Font, c: string) => advance(font, c) + (font.tracking ?? 0);

export function width(font: Font, text: string) {
  let total = 0;
  for (const c of text) total += step(font, c);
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
        const w = step(font, c);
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
    size, design: node.design, monospacedDigit: node.monospacedDigit ?? number, tracking: node.tracking,
    weight: node.weight ?? (number || (!node.size && node.style === "headline") ? "semibold" : "regular"),
  };
  const limit = node.lineLimit ?? (number ? 1 : Infinity);
  const minScale = node.minScale ?? (number ? 0.5 : 1);
  const paragraphs = text.split("\n");
  const widest = (lines: string[], f = font) => lines.reduce((max, line) => Math.max(max, width(f, line)), 0);
  const natural = widest(paragraphs);
  // Smaller type fits more lines into the same height, so the capacity follows the scale.
  const capacityAt = (factor: number) => Math.min(limit, Math.max(1, Math.floor(h / (size * factor * lineSpacing) + 1e-6)));
  const linesAt = (factor: number) => {
    const scaled = { ...font, size: size * factor };
    return capacityAt(factor) === 1 ? paragraphs : wrap(scaled, text, w);
  };
  // A single line also shrinks to the proposed height, like minimumScaleFactor in a short frame.
  const fits = (factor: number) => {
    const lines = linesAt(factor);
    return lines.length <= capacityAt(factor) && widest(lines, { ...font, size: size * factor }) <= w + 0.01 &&
      size * factor * lineSpacing <= h + 0.01;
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
      // A single line scales to fit the width or height exactly, like minimumScaleFactor.
      const exact = Math.min(w / natural, h / (size * lineSpacing));
      scale = exact >= low - 1e-3 && exact < 1 && fits(exact) ? exact : low;
    }
  }
  font.size *= scale;
  const capacity = capacityAt(scale);
  const lineHeight = font.size * lineSpacing;
  const all = linesAt(scale);
  const lines = all.slice(0, capacity);
  const last = lines.length - 1;
  const truncated = all.length > capacity || lines.some(line => width(font, line) > w + 0.01);
  if (truncated) {
    const chars = Array.from(lines[last]);
    let used = width(font, lines[last]) + step(font, "…");
    while (chars.length && used > w) used -= step(font, chars.pop()!);
    lines[last] = used <= w ? chars.join("").trimEnd() + "…" : "";
  }
  const measured = widest(lines);
  return { font, text, lines, lineHeight, natural, truncated, minScale, scale,
    w: truncated ? Math.min(w, natural) : measured, h: pixels(lines.length * lineHeight) };
}
