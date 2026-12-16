import type { Node } from "../preview/layout.js";

const colors = { cloud: "#CDD6F4", sun: "#F9E2AF", moon: "#B4BEFE", sunset: "#FAB387" };
const spacer: Node = { type: "spacer", minLength: 0 };
const label = (text: string, extra: Partial<Node> = {}): Node =>
  ({ type: "text", text, lineLimit: 1, size: 13, weight: "semibold", ...extra });
const icon = (key: string): Node => ({ type: "icon", name: "{" + key + ".icon}", colors, size: 17 });
const head: Node = {
  type: "hstack", spacing: 0, alignment: "top", frame: { height: 55 },
  children: [
    { type: "vstack", alignment: "leading", spacing: 0, children: [
      { type: "hstack", spacing: 4, frame: { height: 21 }, children: [
        label("{location.place}", { size: 15, minScale: 0.87 }),
        { type: "icon", name: "navigation-arrow", weight: "fill", size: 17 },
      ] },
      label("{weather.temperature:number}°", { size: 28, weight: "regular" }),
    ] },
    spacer,
    { type: "vstack", alignment: "trailing", spacing: 6, children: [
      { type: "hstack", spacing: 4, frame: { height: 21 }, children: [
        icon("weather"), label("{weather.condition}", { minScale: 0.8 }),
      ] },
      label("H: {weather.high:number}° T: {weather.low:number}°", { monospacedDigit: true }),
    ] },
  ],
};
const strip: Node = { type: "hstack", spacing: 0, frame: { height: 57, maxWidth: "infinity" }, children: [] };
const keys = ["location.place", "weather.temperature", "weather.icon", "weather.condition", "weather.high", "weather.low"];
for (let i = 1; i <= 6; i++) {
  const hour = "weather.hour" + i;
  keys.push(hour + ".time", hour + ".icon", hour + ".temperature");
  if (i > 1) strip.children!.push(spacer);
  strip.children!.push({ type: "vstack", spacing: 2, children: [
    label("{" + hour + ".time}", { fixedSize: true, color: "#A6ADC8" }),
    { type: "zstack", frame: { height: 21 }, children: [icon(hour)] },
    label("{" + hour + ".temperature:number}°", { fixedSize: true, monospacedDigit: true }),
  ] });
}
export const reference = {
  formatVersion: 2, id: "forecast", name: "Forecast", symbol: "cloud", tint: "blue", version: 1,
  dataBindings: keys,
  widgets: {
    background: "#1E1E2E",
    systemMedium: { type: "vstack", spacing: 0, padding: 4, color: "#CDD6F4", children: [head, spacer, strip] },
  },
};
