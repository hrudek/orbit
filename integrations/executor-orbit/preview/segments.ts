import { operand, type Data } from "./data.js";

export type Segment = { value: number | string; color: string; label?: string };
export type Piece = { index: number; start: number; length: number };

// The app's MiniAppNode.SegmentedBar (Shared/MiniApp/SegmentedBar.swift), kept in step by docs/fixtures/segmented-bar-layout.json.
export const defaultHeight = 8;
const defaultSpacing = 2;

export function shares(values: unknown[]): number[] {
  const parts = values.map((value) => (typeof value === "number" && Number.isFinite(value) && value > 0 ? value : 0));
  const largest = Math.max(0, ...parts);
  if (largest === 0) return parts;
  const scaled = parts.map((part) => part / largest);
  const sum = scaled.reduce((total, part) => total + part, 0);
  return scaled.map((part) => part / sum);
}

export function pieces(shares: number[], width: number, spacing = defaultSpacing, minLength = 0): Piece[] {
  const drawn = shares.map((share, index) => ({ share, index })).filter(({ share }) => share > 0);
  if (!drawn.length || width <= 0) return [];
  const gap = drawn.length > 1 ? Math.min(spacing, width / 2 / (drawn.length - 1)) : 0;
  const available = width - gap * (drawn.length - 1);
  const minimum = Math.min(minLength, available / drawn.length);
  const short = new Set<number>();
  let scale = available;
  while (short.size < drawn.length) {
    const rest = drawn.filter(({ index }) => !short.has(index));
    scale = (available - minimum * short.size) / rest.reduce((sum, { share }) => sum + share, 0);
    const tooShort = rest.filter(({ share }) => share * scale < minimum);
    if (!tooShort.length) break;
    for (const { index } of tooShort) short.add(index);
  }
  let start = 0;
  return drawn.map(({ share, index }) => {
    const piece = { index, start, length: short.has(index) ? minimum : share * scale };
    start += piece.length + gap;
    return piece;
  });
}

export const barPieces = (segments: Segment[], data: Data, width: number, spacing?: number, minLength?: number) =>
  pieces(shares(segments.map(({ value }) => operand(data, value))), width, spacing, minLength);
