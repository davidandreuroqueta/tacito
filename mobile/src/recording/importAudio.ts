import { meetingAudio } from "@modules/meeting-audio";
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

async function readable({ uri, name }: Incoming): Promise<{ source: File; name: string }> {
  if (!uri.startsWith("content:") || !meetingAudio?.takeLent) return { source: new File(uri), name };
  const copy = emptyFile("incoming");
  const lentAs = await meetingAudio.takeLent(uri, copy.uri);
  return { source: copy, name: lentAs || name };
}

export async function addAudio(audio: Incoming): Promise<string> {
  const { source, name } = await readable(audio);
  const converted = emptyFile("import.m4a");
  try {
    await phoneArchiver.archive(source.uri, converted.uri);
    const seconds = await phoneArchiver.seconds(converted.uri);
    const title = name.replace(/\.[^.]+$/, "").trim() || t("importedAudio");
    const meeting = { id: randomUUID(), title, project: "", system: Platform.OS, imported: true };
    const folder = library.begin(startOf(audio.ended, seconds), meeting);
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
