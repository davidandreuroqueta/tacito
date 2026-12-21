import { t } from "@/i18n/texts";
import { phoneArchiver, recoverUnfinished } from "@/recording/close";
import { rawPath } from "@/recording/options";
import { library } from "@/state/app";

export async function retryMeeting(folder: string): Promise<void> {
  library.retry(folder);
  if (library.meeting(folder)?.state === "recording") {
    await recoverUnfinished(library, rawPath, phoneArchiver, t("recoveredWarning"));
  }
}
