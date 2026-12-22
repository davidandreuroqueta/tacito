import { rawPath } from "@/recording/options";
import { forgetSent } from "@/sharepoint/send";
import { clearShared } from "@/sharing/bundleFile";
import { library } from "@/state/app";
import { queue } from "@/transcription/controller";
import { interrupt } from "@/transcription/engine";

export async function deleteMeeting(folder: string): Promise<void> {
  library.remove(folder);
  library.files.remove(rawPath(folder));
  forgetSent(library, folder);
  clearShared();
  if (queue.current()?.folder === folder) await interrupt();
}

export async function deleteOutdated(): Promise<void> {
  const outdated = library.deleted().filter((meeting) => library.daysLeft(meeting) === 0);
  for (const { folder } of outdated) await deleteMeeting(folder);
}
