import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import type { Plugin } from "vite";

const FIXTURES = "Fixtures.xcstrings";
const PREFIX = "virtual:strings/";
const RESOURCES = resolve(import.meta.dirname, "../../Sources/TacitoCore/Resources");
const DESKTOP = resolve(import.meta.dirname, "../locales/desktop.json");

type Unit = { stringUnit?: { value: string } };
type Localization = Unit & { variations?: { plural?: Record<string, Unit> } };
type Catalog = { strings: Record<string, { localizations?: Record<string, Localization> }> };
type Text = string | Record<string, string>;

function forms(localization: Localization | undefined): Text | undefined {
  if (localization?.stringUnit) return localization.stringUnit.value;
  const plural = localization?.variations?.plural;
  if (!plural) return undefined;
  const units = Object.entries(plural).map(([form, unit]) => [form, unit.stringUnit?.value ?? ""]);
  return Object.fromEntries(units) as Record<string, string>;
}

function catalog(name: string): Catalog {
  return JSON.parse(readFileSync(resolve(RESOURCES, name), "utf8")) as Catalog;
}

export function table(name: string, language: string): Record<string, Text> {
  const texts: Record<string, Text> = {};
  for (const [key, entry] of Object.entries(catalog(name).strings)) {
    const text = forms(entry.localizations?.[language]) ?? (name === FIXTURES ? key : undefined);
    if (text !== undefined) texts[key] = text;
  }
  if (name === FIXTURES) return texts;
  const own = JSON.parse(readFileSync(DESKTOP, "utf8")) as Record<string, Record<string, Text>>;
  for (const [key, entry] of Object.entries(own)) {
    const text = entry[language];
    if (text !== undefined) texts[key] = text;
  }
  return texts;
}

export function strings(): Plugin {
  return {
    name: "tacito-strings",
    resolveId: (id) => (id.startsWith(PREFIX) ? `\0${id}` : undefined),
    load(id) {
      if (!id.startsWith(`\0${PREFIX}`)) return undefined;
      const [kind, language] = id.slice(PREFIX.length + 1).split("/");
      const name = kind === "fixtures" ? FIXTURES : "Localizable.xcstrings";
      return `export default ${JSON.stringify(table(name, language ?? "en"))}`;
    },
  };
}
