import { meetingAudio } from "@modules/meeting-audio";
import { MEETINGS } from "@/meetings/library";
import { RAW_FOLDER } from "@/recording/options";
import { library, settings } from "@/state/app";

export async function applyBackupChoice(): Promise<void> {
  const { backup } = settings.current();
  for (const folder of [MEETINGS, RAW_FOLDER]) {
    library.files.makeFolder(folder);
    await meetingAudio?.setInBackup(library.files.uri(folder), backup);
  }
}
