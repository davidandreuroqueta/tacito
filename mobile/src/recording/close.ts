import { meetingAudio } from "@modules/meeting-audio";
import { AUDIO_FILE, type Library } from "@/meetings/library";

export type Archiver = {
  archive: (source: string, destination: string) => Promise<void>;
  seconds: (source: string) => Promise<number>;
};

export const phoneArchiver: Archiver = {
  archive: async (source, destination) => {
    if (!meetingAudio) throw new Error("this build has no audio module");
    await meetingAudio.archive(source, destination);
  },
  seconds: async (source) => (await meetingAudio?.seconds(source)) ?? 0,
};

export async function closeRecording(
  library: Library,
  folder: string,
  raw: string,
  archiver: Archiver,
  warnings: string[] = [],
): Promise<void> {
  const { files } = library;
  const audio = files.uri(library.path(folder, AUDIO_FILE));
  await archiver.archive(files.uri(raw), audio);
  library.recorded(folder, await archiver.seconds(audio), warnings);
  files.remove(raw);
}

export async function recoverUnfinished(
  library: Library,
  rawOf: (folder: string) => string,
  archiver: Archiver,
  warning: string,
): Promise<number> {
  const unfinished = library.meetings().filter((meeting) => meeting.state === "recording");
  for (const { folder } of unfinished) {
    try {
      await closeRecording(library, folder, rawOf(folder), archiver, [warning]);
    } catch (error) {
      library.failed(folder, error instanceof Error ? error.message : String(error));
    }
  }
  return unfinished.length;
}
