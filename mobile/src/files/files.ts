export type Files = {
  list(folder: string): string[];
  exists(path: string): boolean;
  size(path: string): number;
  readText(path: string): string;
  writeText(path: string, text: string): void;
  makeFolder(path: string): void;
  remove(path: string): void;
  uri(path: string): string;
};

export function readJson(files: Files, path: string): unknown {
  if (!files.exists(path)) return undefined;
  try {
    return JSON.parse(files.readText(path));
  } catch {
    return undefined;
  }
}

export function writeJson(files: Files, path: string, value: unknown): void {
  files.writeText(path, `${JSON.stringify(value, null, 2)}\n`);
}

export type Json = Record<string, unknown>;

export function asObject(value: unknown): Json {
  return typeof value === "object" && value !== null && !Array.isArray(value) ? (value as Json) : {};
}

export function asList(value: unknown): unknown[] {
  return Array.isArray(value) ? value : [];
}

export function asText(value: unknown): string {
  return typeof value === "string" ? value : "";
}

export function asNumber(value: unknown): number {
  return typeof value === "number" && Number.isFinite(value) ? value : 0;
}
