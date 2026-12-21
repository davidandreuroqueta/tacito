import type { Files } from "@/files/files";

export function memoryFiles(contents: Record<string, string> = {}): Files {
  const texts = new Map(Object.entries(contents));
  const read = (path: string): string => {
    const text = texts.get(path);
    if (text === undefined) throw new Error(`no such file: ${path}`);
    return text;
  };
  return {
    list: (folder) => [
      ...new Set(
        [...texts.keys()]
          .filter((path) => path.startsWith(`${folder}/`))
          .map((path) => path.slice(folder.length + 1).split("/")[0] ?? ""),
      ),
    ],
    exists: (path) => texts.has(path) || [...texts.keys()].some((other) => other.startsWith(`${path}/`)),
    size: (path) => read(path).length,
    readText: read,
    writeText: (path, text) => void texts.set(path, text),
    makeFolder: () => undefined,
    remove: (path) => {
      for (const other of [...texts.keys()]) {
        if (other === path || other.startsWith(`${path}/`)) texts.delete(other);
      }
    },
    uri: (path) => `memory:///${path}`,
  };
}
