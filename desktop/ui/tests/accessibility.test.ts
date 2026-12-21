import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import { describe, expect, it } from "vitest";
import { nextIndex } from "../src/lib/keys";

const TEXT = 4.5;
const CONTROL = 3;
const [light = "", dark = ""] = readFileSync(resolve(import.meta.dirname, "../src/brand.css"), "utf8")
  .split(":root {")
  .slice(1);

function tokens(css: string): Record<string, string> {
  return Object.fromEntries(
    [...css.matchAll(/--([\w-]+): (#[0-9a-f]{6});/g)].map((match) => [match[1] ?? "", match[2] ?? ""]),
  );
}

const themes = { light: tokens(light), dark: { ...tokens(light), ...tokens(dark) } };

function luminance(color: string): number {
  const [red = 0, green = 0, blue = 0] = [1, 3, 5].map((start) => {
    const value = parseInt(color.slice(start, start + 2), 16) / 255;
    return value <= 0.04045 ? value / 12.92 : ((value + 0.055) / 1.055) ** 2.4;
  });
  return 0.2126 * red + 0.7152 * green + 0.0722 * blue;
}

function contrast(one: string, other: string): number {
  const [darker = 0, lighter = 0] = [luminance(one), luminance(other)].sort((a, b) => a - b);
  return (lighter + 0.05) / (darker + 0.05);
}

describe.each(Object.entries(themes))("the %s theme", (_, theme) => {
  const against = (color: string, ...backgrounds: string[]) =>
    Math.min(...backgrounds.map((name) => contrast(color, theme[name] ?? "")));

  it("has readable secondary text and placeholders", () => {
    expect(against(theme["secondary"] ?? "", "card", "background", "chip", "muted")).toBeGreaterThan(TEXT);
  });

  it("has readable white text on pink", () => {
    expect(against("#ffffff", "pink-fill")).toBeGreaterThan(TEXT);
  });

  it("shows both positions of a switch", () => {
    expect(against(theme["switch-on"] ?? "", "card")).toBeGreaterThan(CONTROL);
    expect(against(theme["switch-off"] ?? "", "card")).toBeGreaterThan(CONTROL);
    expect(against("#ffffff", "switch-on", "switch-off")).toBeGreaterThan(CONTROL);
  });
});

describe("the arrow keys", () => {
  it("move through a group and come round", () => {
    expect(nextIndex("ArrowRight", 0, 3)).toBe(1);
    expect(nextIndex("ArrowDown", 2, 3)).toBe(0);
    expect(nextIndex("ArrowLeft", 0, 3)).toBe(2);
    expect(nextIndex("Home", 2, 3)).toBe(0);
    expect(nextIndex("End", 0, 3)).toBe(2);
  });

  it("leave the other keys alone", () => {
    expect(nextIndex("Enter", 0, 3)).toBeUndefined();
    expect(nextIndex("ArrowRight", 0, 0)).toBeUndefined();
  });
});
