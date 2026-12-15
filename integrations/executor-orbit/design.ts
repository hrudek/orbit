/**
 * Design check for a web app's page: how native it will look on the phone. Separate from validity: a manifest
 * with design errors still validates, stores and syncs. Same rules as MiniAppDesign.swift in the iOS app; both
 * run the shared fixtures in docs/fixtures/design.
 */
export type Severity = "error" | "warning";
export type DesignIssue = { severity: Severity; rule: string; path: string; message: string };

const phoneWidth = 430;
const minTextPx = 11;
const manyColors = 6;
const manyRecords = 5;

const systemFamilies = new Set([
  "-apple-system", "system-ui", "blinkmacsystemfont", "ui-sans-serif", "ui-serif", "ui-monospace", "ui-rounded",
  "sans-serif", "serif", "monospace", "inherit", "initial", "unset", "revert",
  "sf pro", "sf pro text", "sf pro display", "sf pro rounded", "sf mono", "sf compact", "new york",
  "helvetica neue", "helvetica", "arial", "segoe ui", "roboto", "noto sans", "ubuntu", "cantarell",
  "apple color emoji", "segoe ui emoji", "segoe ui symbol", "noto color emoji",
  "menlo", "monaco", "consolas", "courier", "courier new", "liberation mono",
]);

const all = (text: string, pattern: RegExp) => [...text.matchAll(pattern)];
const blocks = (html: string, tag: string) =>
  all(html, new RegExp(`<${tag}\\b[^>]*>([\\s\\S]*?)</${tag}\\s*>`, "gi")).map((match) => match[1]);

/** Index just past the bracket that closes the one at `start`, skipping quoted strings; text.length if unclosed. */
function closing(text: string, start: number): number {
  let depth = 0;
  for (let index = start; index < text.length; index++) {
    const char = text[index];
    if (char === '"' || char === "'" || char === "`") {
      for (index++; index < text.length && text[index] !== char; index++) if (text[index] === "\\") index++;
    } else if (char === "(" || char === "[" || char === "{") depth++;
    else if (char === ")" || char === "]" || char === "}") {
      depth--;
      if (depth === 0) return index + 1;
    }
  }
  return text.length;
}

/** The text without each match of `opener` (not global, ending in a bracket) and the bracketed part it opens. */
function removeBracketed(text: string, opener: RegExp): string {
  let rest = text;
  for (let match = opener.exec(rest); match; match = opener.exec(rest)) {
    const bracket = match.index + match[0].length - 1;
    rest = rest.slice(0, match.index) + rest.slice(closing(rest, bracket));
  }
  return rest;
}

/** Style sheets and style attributes as CSS, without comments; attributes become `{...}` blocks. */
function css(html: string): string {
  const attributes = all(html, /\sstyle\s*=\s*(?:"([^"]*)"|'([^']*)')/gi).map((match) => `{${match[1] ?? match[2]}}`);
  return [...blocks(html, "style"), ...attributes].join("\n").replace(/\/\*[\s\S]*?\*\//g, "");
}

const px = (value: string, unit: string) => Number(value) * (unit.toLowerCase() === "pt" ? 4 / 3 : 1);

function hoverOnly(page: string): string | undefined {
  if (!/mouse(over|enter)/.test(page) || /click|pointer|touch/.test(page)) return undefined;
  return "reacts to mouseover/mouseenter but not to taps; a phone has no hover, handle click instead";
}

function fixedWidth(style: string): string | undefined {
  const unconditional = removeBracketed(style, /@(?:media|container)\b[^{]*\{/i);
  for (const match of all(unconditional, /(?<![-\w])((?:min-)?width)\s*:\s*(\d+(?:\.\d+)?)(px|pt)\b/gi)) {
    if (px(match[2], match[3]) > phoneWidth) {
      return `${match[1]}: ${match[2]}${match[3]} is wider than the phone (${phoneWidth} pt); use max-width or a percentage`;
    }
  }
  return undefined;
}

function tinyText(style: string): string | undefined {
  const sizes = [
    ...all(style, /(?<![-\w])font-size\s*:\s*(\d*\.?\d+)(px|pt)\b/gi),
    ...all(style, /(?<![-\w])font\s*:[^;{}]*?(?<![\w.])(\d*\.?\d+)(px|pt)\b/gi),
  ];
  for (const match of sizes) {
    const size = px(match[1], match[2]);
    if (size > 0 && size < minTextPx) {
      return `text at ${match[1]}${match[2]} is unreadable on the phone; use at least ${minTextPx} px, better the inherited size`;
    }
  }
  return undefined;
}

function ownViewport(page: string): string | undefined {
  if (!/<meta\b[^>]*name\s*=\s*["']?viewport/.test(page)) return undefined;
  return "Orbit sets the viewport and replaces this <meta name=\"viewport\">; leave it out";
}

function fontFamilies(style: string): string | undefined {
  const stacks = [
    ...all(style, /(?<![-\w])font-family\s*:\s*([^;{}]*)/gi).map((match) => match[1]),
    ...all(style, /(?<![-\w])font\s*:[^;{}]*?(?<![\w.])\d*\.?\d+(?:px|pt|em|rem|%|vw|vh)(?:\s*\/\s*[^\s;{}]+)?\s+([^;{}]*)/gi)
      .map((match) => match[1]),
  ];
  const foreign = new Set<string>();
  for (const stack of stacks) {
    if (stack.includes("var(")) continue;
    for (const family of stack.split(",")) {
      const name = family.replace(/!important/i, "").trim().replace(/^["']|["']$/g, "").trim().toLowerCase();
      if (name && !systemFamilies.has(name)) foreign.add(name);
    }
  }
  if (foreign.size === 0) return undefined;
  const names = [...foreign].slice(0, 3).map((name) => `"${name}"`).join(", ");
  return `font-family ${names} is not the system font; inherit Orbit's font (-apple-system / system-ui)`;
}

function hardCodedColors(style: string): string | undefined {
  const colors = new Set<string>();
  for (const [, body] of all(style, /\{([^{}]*)\}/g)) {
    const declarations = removeBracketed(body, /var\(/i);
    for (const [color] of all(declarations, /#(?:[0-9a-f]{8}|[0-9a-f]{6}|[0-9a-f]{3,4})\b|(?:rgb|hsl)a?\([^)]*\)/gi)) {
      colors.add(color.toLowerCase().replace(/\s+/g, ""));
    }
  }
  if (colors.size < manyColors) return undefined;
  return `${colors.size} hard-coded colors; use var(--orbit-text), var(--orbit-secondary), var(--orbit-tint) and the other theme colors so light and dark mode work`;
}

function websiteChrome(page: string): string | undefined {
  const parts: string[] = [];
  if (blocks(page, "header").some((header) => /<img\b|<svg\b|logo/.test(header))) parts.push("a logo header");
  if (/<nav\b/.test(page)) parts.push("<nav>");
  if (/<footer\b/.test(page)) parts.push("<footer>");
  if (parts.length === 0) return undefined;
  return `website chrome (${parts.join(", ")}); an app screen starts with its content, Orbit shows the title and navigation`;
}

function hoverStates(style: string): string | undefined {
  if (!/:hover\b/i.test(style) || /:active\b/i.test(style)) return undefined;
  return ":hover without :active; a tap never hovers, give buttons and rows a pressed state with :active";
}

function fixedLocale(script: string): string | undefined {
  const match = /(?:toLocale(?:Date|Time)?String|Intl\.\w+)\s*\(\s*(["'`])([A-Za-z]{2,3}(?:[-_][A-Za-z0-9]{2,8})*)\1/.exec(script);
  if (!match) return undefined;
  return `formats with the fixed locale "${match[2]}"; pass undefined so dates and numbers follow the device region`;
}

function sampleData(script: string): string | undefined {
  if (/orbit\s*\.\s*(?:data|executor)\b/.test(script)) return undefined;
  for (const match of all(script, /\[\s*\{/g)) {
    const array = script.slice(match.index, closing(script, match.index!));
    let records = 0;
    for (let index = 1; index < array.length; index = closing(array, index)) {
      while (index < array.length && /[\s,]/.test(array[index])) index++;
      if (array[index] !== "{") break;
      records++;
    }
    const recordLike = /\b(?:name|title|date|amount|price|time|start|end|due|total|category)\b["']?\s*:|\d{4}-\d{2}-\d{2}/.test(array);
    if (records >= manyRecords && recordLike) {
      return `${records} hard-coded records and no orbit.data or orbit.executor call; real data comes from orbit.data (iOS sources) or orbit.executor (connected services)`;
    }
  }
  return undefined;
}

function externalFetch(script: string): string | undefined {
  const match = /\bfetch\s*\(\s*["'`](https:\/\/[^/"'`$]+)/.exec(script);
  if (!match) return undefined;
  return `fetches ${match[1]}; for data prefer orbit.data (iOS sources) or orbit.executor (connected services)`;
}

/** Errors first, at most one issue per rule, in this order. */
const rules: { rule: string; severity: Severity; check: (page: Page) => string | undefined }[] = [
  { rule: "hover-only", severity: "error", check: (page) => hoverOnly(page.lower) },
  { rule: "fixed-width", severity: "error", check: (page) => fixedWidth(page.style) },
  { rule: "tiny-text", severity: "error", check: (page) => tinyText(page.style) },
  { rule: "viewport", severity: "warning", check: (page) => ownViewport(page.lower) },
  { rule: "font-family", severity: "warning", check: (page) => fontFamilies(page.style) },
  { rule: "colors", severity: "warning", check: (page) => hardCodedColors(page.style) },
  { rule: "website-chrome", severity: "warning", check: (page) => websiteChrome(page.lower) },
  { rule: "hover-states", severity: "warning", check: (page) => hoverStates(page.style) },
  { rule: "locale", severity: "warning", check: (page) => fixedLocale(page.script) },
  { rule: "sample-data", severity: "warning", check: (page) => sampleData(page.script) },
  { rule: "external-fetch", severity: "warning", check: (page) => externalFetch(page.script) },
];

type Page = { lower: string; style: string; script: string };

export function designIssuesInPage(html: string): DesignIssue[] {
  const markup = html.replace(/<!--[\s\S]*?-->/g, "");
  const page: Page = { lower: markup.toLowerCase(), style: css(markup), script: blocks(markup, "script").join("\n") };
  return rules.flatMap(({ rule, severity, check }) => {
    const message = check(page);
    return message ? [{ severity, rule, path: "web.html", message }] : [];
  });
}

/** Design issues of a web app's page; none for a layout app or a page that is not a string. */
export function designIssues(manifest: unknown): DesignIssue[] {
  const html = (manifest as { web?: { html?: unknown } } | null)?.web?.html;
  return typeof html === "string" ? designIssuesInPage(html) : [];
}
