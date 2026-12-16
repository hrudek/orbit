import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";
import { colorValue, evaluate, parse, parseTemplate, type Value } from "../expression.js";
import { formatValue } from "../preview/data.js";

type Typed = { number?: number; text?: string; bool?: boolean; date?: string };
type Case = {
  expr?: string; template?: string; color?: string; data?: Record<string, Typed>; index?: number;
  now?: string; timeZone?: string; locale?: string; expected?: Typed | null; error?: boolean;
};
const fixture = JSON.parse(readFileSync("../../docs/fixtures/expressions.json", "utf8")) as { defaults: Required<Pick<Case, "now" | "timeZone" | "locale">>; cases: Case[] };

const seconds = (iso: string) => Date.parse(iso) / 1000;
const typed = (value: Typed): Value =>
  value.number ?? value.text ?? value.bool ?? { date: seconds(value.date!) };

test("the shared conformance cases", () => {
  assert.ok(fixture.cases.length >= 80);
  const failures: string[] = [];
  for (const item of fixture.cases) {
    const { now, timeZone, locale } = { ...fixture.defaults, ...item };
    const env = {
      value: (key: string) => (item.data?.[key] ? typed(item.data[key]) : undefined),
      now: seconds(now), timeZone, locale, index: item.index,
      format: (value: Value, style?: string) => formatValue(value, style ?? "plain", locale, timeZone),
    };
    const label = item.expr ?? item.template ?? item.color!;
    let actual: Value | undefined | "error";
    if (item.color !== undefined) {
      try {
        actual = item.color.startsWith("=") ? colorValue(evaluate(parse(item.color), env)) : colorValue(item.color) ?? "error";
      } catch {
        actual = "error";
      }
    } else if (item.template !== undefined) {
      const parts = parseTemplate(item.template);
      actual = typeof parts === "string" ? "error" : parts.map((part) => {
        if (typeof part === "string") return part;
        if ("key" in part) return env.value(part.key) === undefined ? "–" : env.format(env.value(part.key)!, part.format);
        const value = evaluate(part.expr, env);
        return value === undefined ? "–" : env.format(value, part.format);
      }).join("");
    } else {
      try {
        actual = evaluate(parse(item.expr!), env);
      } catch {
        actual = "error";
      }
    }
    const expected = item.error ? "error" : item.expected == null ? undefined : typed(item.expected);
    if (JSON.stringify(actual) !== JSON.stringify(expected)) failures.push(`${label} (${now} ${timeZone} ${locale}${item.index === undefined ? "" : " index " + item.index}): got ${JSON.stringify(actual)}, expected ${JSON.stringify(expected)}`);
  }
  assert.deepEqual(failures, []);
});
