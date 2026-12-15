/**
 * Design check for a web app's page: how native it will look on the phone. Separate from validity: a manifest
 * with design errors still validates, stores and syncs. Same rules as MiniAppDesign.swift in the iOS app; both
 * run the shared fixtures in docs/fixtures/design. Every pass is linear in the page size.
 */
export type Severity = "error" | "warning";
export type DesignIssue = { severity: Severity; rule: string; path: string; message: string };

const phoneWidth = 430;
const minTextPx = 11;
const hiddenTextPx = 2;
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

type Declaration = { property: string; value: string };
/** atRules: the preludes of the enclosing at-rules, such as "@media (hover: hover)", one per line. */
type Block = { selector: string; atRules: string; declarations: Declaration[] };
type Page = { markup: string; blocks: Block[]; selectors: string; code: string; svgTargets: Set<string> };

/** Lowercases A-Z only, so offsets stay the same as in the original text. */
const asciiLower = (text: string) => text.replace(/[A-Z]+/g, (letters) => letters.toLowerCase());
const number = String.raw`(\d+(?:\.\d+)?|\.\d+)`;
const pxValue = new RegExp(`^${number}(px|pt)$`, "i");
const sizeToken = new RegExp(`^${number}(px|pt|em|rem|%|vw|vh)(?:/\\S*)?$`, "i");
const px = (value: string, unit: string) => Number(value) * (unit.toLowerCase() === "pt" ? 4 / 3 : 1);

/** Index just past the quoted string that starts at `start`; the end if it is unclosed. */
function stringEnd(text: string, start: number): number {
  for (let index = start + 1; index < text.length; index++) {
    if (text[index] === "\\") index++;
    else if (text[index] === text[start]) return index + 1;
  }
  return text.length;
}

/** The text without each part from `open` to `close`; an unclosed one runs to the end. */
function withoutDelimited(text: string, open: string, close: string): string {
  const parts: string[] = [];
  let from = 0;
  for (let start = text.indexOf(open); start >= 0; start = text.indexOf(open, from)) {
    parts.push(text.slice(from, start));
    const end = text.indexOf(close, start + open.length);
    if (end < 0) return parts.join("");
    from = end + close.length;
  }
  parts.push(text.slice(from));
  return parts.join("");
}

/** Each `<tag …>…</tag>` as [start, bodyStart, bodyEnd, end]; stops at the first one that is not closed. */
function elements(lower: string, tag: string): [number, number, number, number][] {
  const found: [number, number, number, number][] = [];
  let from = 0;
  for (let open = lower.indexOf(`<${tag}`, from); open >= 0; open = lower.indexOf(`<${tag}`, from)) {
    from = open + 1;
    const next = lower[open + tag.length + 1];
    if (next !== undefined && !/[\s/>]/.test(next)) continue;
    const bodyStart = lower.indexOf(">", open);
    if (bodyStart < 0) break;
    const close = lower.indexOf(`</${tag}`, bodyStart);
    if (close < 0) break;
    const end = lower.indexOf(">", close);
    found.push([open, bodyStart + 1, close, end < 0 ? lower.length : end + 1]);
    from = end < 0 ? lower.length : end + 1;
  }
  return found;
}

function bodies(html: string, tag: string): string[] {
  return elements(asciiLower(html), tag).map(([, start, end]) => html.slice(start, end));
}

function withoutElements(html: string, tag: string): string {
  const parts: string[] = [];
  let from = 0;
  for (const [start, , , end] of elements(asciiLower(html), tag)) {
    parts.push(html.slice(from, start));
    from = end;
  }
  parts.push(html.slice(from));
  return parts.join("");
}

/** Each <style> body; one with a media attribute other than all or screen is wrapped in that @media rule. */
function styleSheets(html: string): string[] {
  const lower = asciiLower(html);
  return elements(lower, "style").map(([start, bodyStart, bodyEnd]) => {
    const media = /\smedia\s*=\s*["']?([^"'<>]*)/.exec(lower.slice(start, bodyStart))?.[1].trim() ?? "";
    const body = html.slice(bodyStart, bodyEnd);
    return media === "" || media === "all" || media === "screen" ? body : `@media ${media}{${body}}`;
  });
}

/** Style sheets and style attributes as rule blocks; an attribute is a block with an empty selector. */
function cssBlocks(html: string): Block[] {
  const attributes = [...html.matchAll(/\sstyle\s*=\s*(?:"([^"]*)"|'([^']*)')/gi)].map((match) => `{${match[1] ?? match[2]}}`);
  const css = withoutDelimited([...styleSheets(html), ...attributes].join("\n"), "/*", "*/");
  const blocks: Block[] = [];
  const open: Block[] = [];
  const declare = (text: string) => {
    const colon = text.indexOf(":");
    if (open.length === 0 || colon < 0) return;
    let value = text.slice(colon + 1).trim();
    if (asciiLower(value).endsWith("!important")) value = value.slice(0, -"!important".length).trim();
    open[open.length - 1].declarations.push({ property: text.slice(0, colon).trim().toLowerCase(), value });
  };
  let start = 0;
  let parens = 0;
  for (let index = 0; index < css.length; index++) {
    const char = css[index];
    if (char === '"' || char === "'") {
      index = stringEnd(css, index) - 1;
    } else if (char === "(") {
      parens++;
    } else if (char === ")") {
      parens = Math.max(0, parens - 1);
    } else if (parens > 0) {
      continue;
    } else if (char === ";") {
      declare(css.slice(start, index));
      start = index + 1;
    } else if (char === "{") {
      const selector = asciiLower(css.slice(start, index).trim());
      const atRules = (open[open.length - 1]?.atRules ?? "") + (selector.startsWith("@") ? `${selector}\n` : "");
      open.push({ selector, atRules, declarations: [] });
      start = index + 1;
    } else if (char === "}") {
      declare(css.slice(start, index));
      const block = open.pop();
      if (block) blocks.push(block);
      start = index + 1;
    }
  }
  return blocks.concat(open.reverse());
}

/** Script text without `//` and block comments; strings stay. */
function withoutScriptComments(script: string): string {
  const parts: string[] = [];
  let from = 0;
  for (let index = 0; index < script.length; index++) {
    const char = script[index];
    if (char === '"' || char === "'" || char === "`") {
      index = stringEnd(script, index) - 1;
    } else if (char === "/" && (script[index + 1] === "/" || script[index + 1] === "*")) {
      parts.push(script.slice(from, index));
      const line = script[index + 1] === "/";
      const close = script.indexOf(line ? "\n" : "*/", index + 2);
      from = close < 0 ? script.length : line ? close : close + 2;
      index = from - 1;
    }
  }
  parts.push(script.slice(from));
  return parts.join("");
}

/** The text without each `var(…)`, fallbacks included. */
function withoutVar(text: string): string {
  const lower = asciiLower(text);
  const parts: string[] = [];
  let from = 0;
  for (let at = lower.indexOf("var(", from); at >= 0; at = lower.indexOf("var(", from)) {
    parts.push(text.slice(from, at));
    let depth = 0;
    let index = at + 3;
    for (; index < text.length; index++) {
      const char = text[index];
      if (char === '"' || char === "'") index = stringEnd(text, index) - 1;
      else if (char === "(") depth++;
      else if (char === ")" && --depth === 0) break;
    }
    from = Math.min(text.length, index + 1);
  }
  parts.push(text.slice(from));
  return parts.join("");
}

/** The most `{` items directly inside one `[…]` literal. */
function mostRecords(code: string): number {
  const stack: { char: string; records: number }[] = [];
  let most = 0;
  for (let index = 0; index < code.length; index++) {
    const char = code[index];
    if (char === '"' || char === "'" || char === "`") {
      index = stringEnd(code, index) - 1;
    } else if (char === "(" || char === "[" || char === "{") {
      const top = stack[stack.length - 1];
      if (char === "{" && top?.char === "[") top.records++;
      stack.push({ char, records: 0 });
    } else if (char === ")" || char === "]" || char === "}") {
      const closed = stack.pop();
      if (closed?.char === "[") most = Math.max(most, closed.records);
    }
  }
  return most;
}

/** The size and families of a `font` shorthand, nothing for a system keyword such as -apple-system-body. */
function fontShorthand(value: string): { size: RegExpMatchArray; families: string } | undefined {
  const tokens = value.split(/\s+/).filter(Boolean);
  for (let index = 0; index < tokens.length; index++) {
    const size = sizeToken.exec(tokens[index]);
    if (!size) continue;
    let families = index + 1;
    if (tokens[index].endsWith("/")) families += 1;
    else if (tokens[families] === "/") families += 2;
    else if (tokens[families]?.startsWith("/")) families += 1;
    return { size, families: tokens.slice(families).join(" ") };
  }
  return undefined;
}

const declarations = (page: Page) => page.blocks.flatMap((block) => block.declarations.map((declaration) => ({ block, ...declaration })));

const conditional = (block: Block) => /@(?:media|container)\b/.test(block.atRules);
const hoverMedia = /\(\s*(?:any-)?hover\s*:\s*hover\s*\)|\(\s*(?:any-)?pointer\s*:\s*fine\s*\)/;
const selectorList = (selector: string) => selector.split(",").map((part) => part.trim()).filter(Boolean);
const lastCompound = (selector: string) => selector.split(/[\s>+~]+/).filter(Boolean).pop() ?? "";
const classes = (selector: string) => [...selector.matchAll(/\.([\w-]+)/g)].map((match) => match[1]);

/** Classes (".x"), ids ("#x") and tag names of the elements inside each <svg>, which scale with its viewBox. */
function svgTargets(markup: string): Set<string> {
  const lower = asciiLower(markup);
  const targets = new Set(["svg", "text", "tspan"]);
  for (const [start, , , end] of elements(lower, "svg")) {
    for (const [, tag, attributes] of lower.slice(start, end).matchAll(/<([a-z][\w-]*)([^<>]*)>/g)) {
      targets.add(tag);
      for (const [, kind, quoted, bare] of attributes.matchAll(/\b(class|id)\s*=\s*(?:["']([^"']*)["']|([^\s"'<>]+))/g)) {
        for (const name of (quoted ?? bare).split(/\s+/)) if (name) targets.add(`${kind === "class" ? "." : "#"}${name}`);
      }
    }
  }
  return targets;
}

function targetsSvg(selector: string, targets: Set<string>): boolean {
  const names = [
    ...[...selector.matchAll(/([.#][\w-]+)/g)].map((match) => match[1]),
    ...[...selector.matchAll(/(?:^|[\s>+~,(])([a-z][\w-]*)/g)].map((match) => match[1]),
  ];
  return names.some((name) => targets.has(name));
}

const reveals = (block: Block) => block.declarations.some(({ property, value }) =>
  (property === "display" && !/^none$/i.test(value)) || (property === "visibility" && /^visible$/i.test(value)));

function hoverOnly(page: Page): string | undefined {
  if (/:(?:focus|active)/.test(page.selectors)) return undefined;
  const revealing = page.blocks.filter(reveals);
  const otherReveals = new Map<string, { state: boolean; classes: Set<string> }>();
  for (const selector of revealing.flatMap((block) => selectorList(block.selector))) {
    if (selector.includes(":hover")) continue;
    const target = lastCompound(selector);
    const known = otherReveals.get(target) ?? { state: false, classes: new Set<string>() };
    known.state ||= /:(?:focus|active|checked|target)|\[/.test(selector);
    for (const name of classes(selector)) known.classes.add(name);
    otherReveals.set(target, known);
  }
  for (const block of revealing) {
    if (hoverMedia.test(block.atRules)) continue;
    for (const selector of selectorList(block.selector).filter((part) => part.includes(":hover"))) {
      const base = selector.split(":hover").join("");
      const other = otherReveals.get(lastCompound(base));
      const baseClasses = new Set(classes(base));
      if (other && (other.state || [...other.classes].some((name) => !baseClasses.has(name)))) continue;
      return `"${selector}" shows content only on hover, which a phone never has; also show it on :focus-within or with a tap`;
    }
  }
  return undefined;
}

/** The first width over the phone's that no max-width in the same rule caps. */
function wideFixedWidth(page: Page): string | undefined {
  for (const block of page.blocks) {
    const capped = block.declarations.some(({ property }) => property === "max-width" || property === "max-inline-size");
    if (conditional(block) || capped) continue;
    for (const { property, value } of block.declarations) {
      const size = pxValue.exec(value);
      if ((property === "width" || property === "inline-size") && size && px(size[1], size[2]) > phoneWidth) return `${property}: ${value}`;
    }
  }
  return undefined;
}

const hasScroller = (page: Page) => declarations(page).some(({ property, value }) =>
  (property === "overflow" || property === "overflow-x" || property === "overflow-inline") && /\b(?:auto|scroll|hidden)\b/i.test(value));

function fixedWidth(page: Page): string | undefined {
  const width = wideFixedWidth(page);
  if (!width || hasScroller(page)) return undefined;
  return `${width} is wider than the phone (${phoneWidth} pt); add max-width: 100% or use a percentage`;
}

function wideWidth(page: Page): string | undefined {
  const width = hasScroller(page) ? wideFixedWidth(page) : undefined;
  if (width) return `${width} is wider than the phone (${phoneWidth} pt); fine inside a horizontal scroller, otherwise add max-width: 100%`;
  for (const { block, property, value } of declarations(page)) {
    const size = pxValue.exec(value);
    if (!conditional(block) && (property === "min-width" || property === "min-inline-size") && size && px(size[1], size[2]) > phoneWidth) {
      return `${property}: ${value} is wider than the phone (${phoneWidth} pt); fine inside a horizontal scroller, otherwise drop it`;
    }
  }
  return undefined;
}

/** Print styles, visually hidden text and SVG text, which scales with its viewBox. */
const isExempt = (block: Block, svgTargets: Set<string>) => /\bprint\b/.test(block.atRules) ||
  /sr-only|visually-hidden|screen-reader/.test(block.selector) || targetsSvg(block.selector, svgTargets);

/** Tiny text is certain only in a top-level rule outside html/:root (a rem base), on a page without SVG, which may scale it. */
function certainText(page: Page): (block: Block) => boolean {
  const svg = asciiLower(page.markup).includes("<svg") || page.code.includes("createElementNS");
  return (block) => !svg && block.atRules === "" && !selectorList(block.selector).some((part) => part === "html" || part === ":root");
}

function tinyText(page: Page, counts: (block: Block) => boolean): string | undefined {
  for (const block of page.blocks.filter(counts)) {
    const hidden = block.declarations.some(({ property, value }) => property === "clip" || property === "clip-path" ||
      (property === "position" && /^(?:absolute|fixed)$/i.test(value)) || (property === "opacity" && /^0(?:\.0*)?$/.test(value)));
    for (const { property, value } of block.declarations) {
      const size = property === "font-size" ? pxValue.exec(value) : property === "font" ? fontShorthand(value)?.size : undefined;
      if (!size || !/^p[xt]$/i.test(size[2])) continue;
      const pixels = px(size[1], size[2]);
      if (pixels > 0 && pixels < minTextPx && !(hidden && pixels <= hiddenTextPx) && !isExempt(block, page.svgTargets)) {
        return `text at ${size[1]}${size[2]} is unreadable on the phone; use at least ${minTextPx} px, better the inherited size`;
      }
    }
  }
  return undefined;
}

function ownViewport(page: Page): string | undefined {
  if (!/<meta\b[^<>]*name\s*=\s*["']?viewport/i.test(page.markup)) return undefined;
  return "Orbit sets the viewport and replaces this <meta name=\"viewport\">; leave it out";
}

function fontFamilies(page: Page): string | undefined {
  const foreign = new Set<string>();
  for (const { property, value } of declarations(page)) {
    const stack = property === "font-family" ? value : property === "font" ? fontShorthand(value)?.families : undefined;
    if (stack === undefined || /var\(/i.test(stack)) continue;
    for (const family of stack.split(",")) {
      const name = family.trim().replace(/^["']|["']$/g, "").trim();
      if (name && !systemFamilies.has(name.toLowerCase())) foreign.add(name);
    }
  }
  if (foreign.size === 0) return undefined;
  const names = [...foreign].slice(0, 3).map((name) => `"${name}"`).join(", ");
  return `font-family ${names} is not the system font; inherit Orbit's font (-apple-system / system-ui)`;
}

function hardCodedColors(page: Page): string | undefined {
  const colors = new Set<string>();
  for (const { value } of declarations(page)) {
    for (const [color] of withoutVar(value).matchAll(/#(?:[0-9a-f]{8}|[0-9a-f]{6}|[0-9a-f]{3,4})\b|(?:rgb|hsl)a?\([^()]*\)/gi)) {
      colors.add(color.toLowerCase().replace(/\s+/g, ""));
    }
  }
  if (colors.size < manyColors) return undefined;
  return `${colors.size} hard-coded colors; use var(--orbit-text), var(--orbit-secondary), var(--orbit-tint) and the other theme colors so light and dark mode work`;
}

function websiteChrome(page: Page): string | undefined {
  const lower = asciiLower(page.markup);
  const parts: string[] = [];
  if (bodies(lower, "header").some((header) => /<img\b|<svg\b|logo/.test(header))) parts.push("a logo header");
  if (/<nav\b/.test(lower)) parts.push("<nav>");
  if (/<footer\b/.test(lower)) parts.push("<footer>");
  if (parts.length === 0) return undefined;
  return `website chrome (${parts.join(", ")}); an app screen starts with its content, Orbit shows the title and navigation`;
}

function hoverStates(page: Page): string | undefined {
  if (!page.selectors.includes(":hover") || page.selectors.includes(":active")) return undefined;
  return ":hover without :active; a tap never hovers, give buttons and rows a pressed state with :active";
}

function hoverEvents(page: Page): string | undefined {
  const lower = asciiLower(page.markup);
  const hover = /addEventListener\(\s*["'`]mouse(?:over|enter)["'`]|\.onmouse(?:over|enter)\s*=/.test(page.code) ||
    /\sonmouse(?:over|enter)\s*=/.test(lower);
  const tap = /addEventListener\(\s*["'`](?:click|pointer\w*|touch\w*)["'`]|\.on(?:click|pointer\w+|touch\w+)\s*=|\.on\(\s*["'`]click|\.click\(/.test(page.code) ||
    /\son(?:click|pointer\w+|touch\w+)\s*=/.test(lower);
  if (!hover || tap) return undefined;
  return "listens to mouseover/mouseenter but not to taps; a phone has no hover, also handle click";
}

function fixedLocale(page: Page): string | undefined {
  const match = /(?:toLocale(?:Date|Time)?String|Intl\.\w+)\s*\(\s*(["'`])([A-Za-z]{2,3}(?:[-_][A-Za-z0-9]{2,8})*)\1/.exec(page.code);
  if (!match) return undefined;
  return `formats with the fixed locale "${match[2]}"; pass undefined so dates and numbers follow the device region`;
}

function sampleData(page: Page): string | undefined {
  if (/orbit\s*\.\s*(?:data|executor)\b/.test(page.code)) return undefined;
  const records = mostRecords(page.code);
  const recordLike = /\b(?:name|title|date|amount|price|time|start|end|due|total|category)["']?\s*:|\d{4}-\d{2}-\d{2}/.test(page.code);
  if (records < manyRecords || !recordLike) return undefined;
  return `${records} hard-coded records and no orbit.data or orbit.executor call; real data comes from orbit.data (iOS sources) or orbit.executor (connected services)`;
}

function externalFetch(page: Page): string | undefined {
  const match = /\bfetch\s*\(\s*["'`](https:\/\/[^/"'`$]+)/.exec(page.code);
  if (!match) return undefined;
  return `fetches ${match[1]}; for data prefer orbit.data (iOS sources) or orbit.executor (connected services)`;
}

/** Errors first, at most one issue per rule, in this order. */
const rules: [string, Severity, (page: Page) => string | undefined][] = [
  ["tiny-text", "error", (page) => tinyText(page, certainText(page))],
  ["hover-only", "warning", hoverOnly],
  ["fixed-width", "warning", fixedWidth],
  ["tiny-text", "warning", (page) => tinyText(page, certainText(page)) ? undefined : tinyText(page, () => true)],
  ["viewport", "warning", ownViewport],
  ["font-family", "warning", fontFamilies],
  ["colors", "warning", hardCodedColors],
  ["website-chrome", "warning", websiteChrome],
  ["hover-states", "warning", hoverStates],
  ["hover-events", "warning", hoverEvents],
  ["wide-width", "warning", wideWidth],
  ["locale", "warning", fixedLocale],
  ["sample-data", "warning", sampleData],
  ["external-fetch", "warning", externalFetch],
];

export function designIssuesInPage(html: string): DesignIssue[] {
  const markup = withoutDelimited(html, "<!--", "-->");
  const blocks = cssBlocks(withoutElements(markup, "svg"));
  const page: Page = {
    markup,
    blocks,
    selectors: blocks.map((block) => block.selector).join("\n"),
    code: withoutScriptComments(bodies(markup, "script").join("\n")),
    svgTargets: svgTargets(markup),
  };
  return rules.flatMap(([rule, severity, check]) => {
    const message = check(page);
    return message ? [{ severity, rule, path: "web.html", message }] : [];
  });
}

/** Design issues of a web app's page; none for a layout app or a page that is not a string. */
export function designIssues(manifest: unknown): DesignIssue[] {
  const html = (manifest as { web?: { html?: unknown } } | null)?.web?.html;
  return typeof html === "string" ? designIssuesInPage(html) : [];
}
