export type Language = "en" | "es";
export type Table = Record<string, string | Record<string, string>>;
type Argument = string | number;

let table: Table = {};
let fixtures: Table = {};
let current: Language = "en";

export function setLanguage(language: Language, strings: Table): void {
  current = language;
  table = strings;
}

export function setFixtures(strings: Table): void {
  fixtures = strings;
}

export function language(): Language {
  return current;
}

export function locale(): string {
  return current === "es" ? "es-ES" : "en-US";
}

export async function loadLanguage(language: Language): Promise<void> {
  const strings =
    language === "es"
      ? await import("virtual:strings/localizable/es")
      : await import("virtual:strings/localizable/en");
  setLanguage(language, strings.default);
}

export function fill(format: string, args: readonly Argument[]): string {
  let next = 0;
  return format.replace(/%(?:%|(?:(\d+)\$)?(?:@|lld|ld|d))/g, (match, position?: string) => {
    if (match === "%%") return "%";
    const index = position ? Number(position) - 1 : next;
    next += 1;
    return String(args[index] ?? "");
  });
}

function lookup(strings: Table, key: string, args: readonly Argument[]): string {
  const found = strings[key];
  if (found === undefined) return key;
  if (typeof found === "string") return found;
  const count = args.find((argument) => typeof argument === "number");
  return (count === 1 ? found["one"] : undefined) ?? found["other"] ?? key;
}

export function t(key: string, ...args: Argument[]): string {
  return fill(lookup(table, key, args), args);
}

export function fixture(start: string): string {
  const key = start in fixtures ? start : Object.keys(fixtures).find((key) => key.startsWith(start));
  if (key === undefined) throw new Error(`no fixture starts with ${start}`);
  return lookup(fixtures, key, []);
}
