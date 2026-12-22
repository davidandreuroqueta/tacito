import { Directory, File, FileMode, Paths } from "expo-file-system";
import { AUDIO_FILE, type Library } from "@/meetings/library";
import { BUNDLE_EXTENSION, bundledNames, writeBundle } from "@/sharing/bundle";

const CHUNK = 1 << 20;

async function* chunksOf(uri: string): AsyncGenerator<Uint8Array> {
  const handle = new File(uri).open(FileMode.ReadOnly);
  try {
    for (;;) {
      const bytes = await handle.readBytes(CHUNK);
      if (bytes.length === 0) return;
      yield bytes;
    }
  } finally {
    handle.close();
  }
}

const shared = (): Directory => new Directory(Paths.cache, "shared");

export function clearShared(): void {
  if (shared().exists) shared().delete();
}

function emptyFile(name: string): File {
  clearShared();
  const file = new File(shared(), name);
  file.create({ intermediates: true, overwrite: true });
  return file;
}

export async function bundleMeeting(library: Library, folder: string, withAudio: boolean): Promise<string> {
  const names = bundledNames(
    (name) => library.files.exists(library.path(folder, name)),
    withAudio ? AUDIO_FILE : undefined,
  );
  const bundle = emptyFile(`${folder}${BUNDLE_EXTENSION}`);
  const output = bundle.open(FileMode.WriteOnly);
  try {
    await writeBundle(
      names.map((name) => ({ name, chunks: chunksOf(library.files.uri(library.path(folder, name))) })),
      (bytes) => {
        output.writeBytesSync(bytes);
      },
    );
  } finally {
    output.close();
  }
  return bundle.uri;
}

export function copyOf(uri: string, name: string): string {
  const copy = emptyFile(name);
  new File(uri).copySync(copy, { overwrite: true });
  return copy.uri;
}

export function textFile(name: string, text: string): string {
  const file = emptyFile(name);
  file.writeSync(text);
  return file.uri;
}
