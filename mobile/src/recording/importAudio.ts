import { randomUUID } from "expo-crypto";
import { getDocumentAsync } from "expo-document-picker";
import { File, Paths } from "expo-file-system";
import { Platform } from "react-native";
import { t } from "@/i18n/texts";
import { AUDIO_FILE } from "@/meetings/library";
import { phoneArchiver } from "@/recording/close";
import { bring, type Incoming } from "@/recording/incoming";
import { library } from "@/state/app";

const startOf = (ended: number | null | undefined, seconds: number): Date =>
  new Date(Math.min(ended ?? Date.now(), Date.now()) - seconds * 1000);

function emptyFile(name: string): File {
  const file = new File(Paths.cache, name);
  if (file.exists) file.delete();
  return file;
}

async function readable(uri: string): Promise<File> {
  if (!uri.startsWith("content:")) return new File(uri);
  const copy = emptyFile("incoming");
  await new File(uri).copy(copy);
  return copy;
}

export async function addAudio({ uri, name, ended }: Incoming): Promise<string> {
  const source = await readable(uri);
  const converted = emptyFile("import.m4a");
  try {
    await phoneArchiver.archive(source.uri, converted.uri);
    const seconds = await phoneArchiver.seconds(converted.uri);
    const title = name.replace(/\.[^.]+$/, "").trim() || t("importedAudio");
    const meeting = { id: randomUUID(), title, project: "", system: Platform.OS, imported: true };
    const folder = library.begin(startOf(ended, seconds), meeting);
    converted.moveSync(new File(library.files.uri(library.path(folder, AUDIO_FILE))));
    library.recorded(folder, seconds);
    return folder;
  } finally {
    if (source.exists) source.delete();
  }
}

export async function pickAudio(): Promise<boolean> {
  const picked = await getDocumentAsync({ type: "audio/*", copyToCacheDirectory: true });
  const audio = picked.assets?.[0];
  if (audio) bring({ uri: audio.uri, name: audio.name, ended: audio.lastModified });
  return audio !== undefined;
}
