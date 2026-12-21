import { Directory, File, Paths } from "expo-file-system";
import type { Files } from "@/files/files";

const at = (path: string): string => `${Paths.document.uri.replace(/\/$/, "")}/${encodeURI(path)}`;

export const phoneFiles: Files = {
  list: (folder) => {
    const directory = new Directory(at(folder));
    return directory.exists ? directory.list().map((item) => item.name) : [];
  },
  exists: (path) => new File(at(path)).exists || new Directory(at(path)).exists,
  size: (path) => new File(at(path)).size,
  readText: (path) => new File(at(path)).textSync(),
  writeText: (path, text) => {
    const partial = new File(`${at(path)}.tmp`);
    partial.create({ intermediates: true, overwrite: true });
    partial.writeSync(text);
    partial.moveSync(new File(at(path)), { overwrite: true });
  },
  makeFolder: (path) => {
    new Directory(at(path)).create({ intermediates: true, idempotent: true });
  },
  remove: (path) => {
    const file = new File(at(path));
    if (file.exists) file.delete();
    const directory = new Directory(at(path));
    if (directory.exists) directory.delete();
  },
  uri: at,
};
