import { meetingAudio, type RecordingNotice } from "@modules/meeting-audio";
import { t } from "@/i18n/texts";
import { session } from "@/state/app";

let last = "";

function noticeNow(): RecordingNotice {
  const { phase, seconds, silent } = session.current();
  const live = phase === "recording";
  return {
    title: t(live ? (silent ? "silent" : "recordingNow") : "paused"),
    text: t("backToRecording"),
    channel: t("recordingChannel"),
    since: live ? Date.now() - seconds * 1000 : null,
  };
}

function show(): void {
  const { phase, silent } = session.current();
  const next = session.busy() && phase !== "starting" ? `${phase} ${silent}` : "";
  if (next === last) return;
  if (!next || meetingAudio?.replaceNotice?.(noticeNow())) last = next;
}

export const watchRecordingActivity = (): (() => void) => session.subscribe(show);
