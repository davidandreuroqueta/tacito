import { AppState } from "react-native";
import { t } from "@/i18n/texts";
import { phoneArchiver, recoverUnfinished } from "@/recording/close";
import { rawPath } from "@/recording/options";
import { watchRecordingActivity } from "@/recording/recordingActivity";
import { TICK_MS } from "@/recording/session";
import { clearShared } from "@/sharing/bundleFile";
import { library, session } from "@/state/app";
import { applyBackupChoice } from "@/state/backup";
import { deleteOutdated } from "@/state/deleteMeeting";
import { watchForTranscriptions } from "@/transcription/controller";

export function startBackgroundWork(): () => void {
  const ticking = setInterval(() => {
    session.tick();
  }, TICK_MS);
  const returning = AppState.addEventListener("change", (state) => {
    if (state === "active" && session.current().phase === "interrupted") session.resume();
  });
  if (!session.busy()) void recoverUnfinished(library, rawPath, phoneArchiver, t("recoveredWarning"));
  clearShared();
  void deleteOutdated();
  void applyBackupChoice();
  const stopShowing = watchRecordingActivity();
  const stopWatching = watchForTranscriptions();
  return () => {
    clearInterval(ticking);
    returning.remove();
    stopShowing();
    stopWatching();
  };
}
