import { readFileSync, readdirSync } from "node:fs";
import { join, resolve } from "node:path";
import { describe, expect, it } from "vitest";
import { table } from "../strings";

const DESKTOP = resolve(import.meta.dirname, "../..");
const CALL = /(?:\bt|\b(?:text|phrase)!)\(\s*("(?:[^"\\]|\\.)*")/g;
const DYNAMIC = /[^.\w]t\(\s*[^"\s)]/;

function sources(folder: string, endings: string[]): string[] {
  return readdirSync(join(DESKTOP, folder), { recursive: true, encoding: "utf8" })
    .filter((name) => endings.some((ending) => name.endsWith(ending)))
    .map((name) => readFileSync(join(DESKTOP, folder, name), "utf8"));
}

const interfaceCode = sources("ui/src", [".svelte", ".ts"]);
const code = [...interfaceCode, ...sources("crates", [".rs"])];
const keys = new Set(
  code.flatMap((text) => [...text.matchAll(CALL)].map((match) => JSON.parse(match[1] ?? "") as string)),
);

describe("the texts of the desktop app", () => {
  it("are all translated into Spanish", () => {
    const spanish = table("Localizable.xcstrings", "es");
    const missing = [...keys].filter((key) => !(key in spanish));
    expect(missing).toEqual([]);
  });

  it("do not name the systems they do not run on", () => {
    const foreign = [...keys].filter((key) => /\bMac\b|macOS|Finder|Keychain|[⌘⌥]/.test(key));
    expect(foreign).toEqual([]);
  });

  it("keep no desktop translation that nobody uses", () => {
    const own = Object.keys(
      JSON.parse(readFileSync(join(DESKTOP, "locales/desktop.json"), "utf8")) as object,
    );
    expect(own.filter((key) => !keys.has(key))).toEqual([]);
  });

  it("are always written where they are used, so this test can find them", () => {
    const dynamic = interfaceCode.filter(
      (text) => DYNAMIC.test(text) && !text.includes("export function t("),
    );
    expect(dynamic).toEqual([]);
  });
});
