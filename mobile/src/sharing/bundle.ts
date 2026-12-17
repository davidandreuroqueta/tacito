import { Zip, ZipPassThrough } from "fflate";

export type BundleFile = { name: string; chunks: AsyncIterable<Uint8Array> | Iterable<Uint8Array> };

export const BUNDLE_EXTENSION = ".tacito";
export const BUNDLE_TYPE = "application/vnd.tacito.meeting+zip";
export const BUNDLE_UTI = "io.github.davidandreuroqueta.tacito.meeting";

const TEXTS = ["meta.json", "transcript.json", "notes.md", "notes.json"];

export function bundledNames(present: (name: string) => boolean, audio: string | undefined): string[] {
  return [...TEXTS, ...(audio ? [audio] : [])].filter(present);
}

const NOTHING = new Uint8Array(0);

export async function writeBundle(files: BundleFile[], write: (bytes: Uint8Array) => void): Promise<void> {
  let failure: Error | undefined;
  const zip = new Zip((error, bytes) => {
    if (error) failure = error;
    else write(bytes);
  });
  for (const file of files) {
    const entry = new ZipPassThrough(file.name);
    zip.add(entry);
    for await (const bytes of file.chunks) entry.push(bytes);
    entry.push(NOTHING, true);
  }
  zip.end();
  if (failure) throw failure;
}
