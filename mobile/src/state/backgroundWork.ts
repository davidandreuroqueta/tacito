import { AppState } from "react-native";
import { t } from "@/i18n/texts";
import { phoneArchiver, recoverUnfinished } from "@/recording/close";
import { rawPath } from "@/recording/options";
import { library, session } from "@/state/app";
import { watchForTranscriptions } from "@/transcription/controller";

const TICK_MS = 100;

export function startBackgroundWork(): () => void {
  const ticking = setInterval(() => {
    session.tick();
  }, TICK_MS);
  const returning = AppState.addEventListener("change", (state) => {
    if (state === "active" && session.current().phase === "interrupted") session.resume();
  });
  if (!session.busy()) void recoverUnfinished(library, rawPath, phoneArchiver, t("recoveredWarning"));
  const stopWatching = watchForTranscriptions();
  return () => {
    clearInterval(ticking);
    returning.remove();
    stopWatching();
  };
}
