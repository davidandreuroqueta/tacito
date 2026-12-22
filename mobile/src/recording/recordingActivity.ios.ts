import { addUserInteractionListener, type LiveActivity } from "expo-widgets";
import { t } from "@/i18n/texts";
import { clock } from "@/meetings/names";
import { recordingActivity, type ActivityProps } from "@/recording/activityLayout";
import { session } from "@/state/app";

const RECORDING_URL = "tacito://record";

let shown: LiveActivity<ActivityProps> | undefined;
let last = "";

function propsNow(): ActivityProps {
  const { phase, seconds, silent } = session.current();
  const live = phase === "recording";
  return {
    live,
    since: Date.now() - seconds * 1000,
    clock: clock(seconds),
    state: t(live ? (silent ? "silent" : "recordingNow") : "paused"),
    toggle: t(live ? "pause" : "resume"),
    finish: t("finish"),
  };
}

async function show(): Promise<void> {
  const { phase, silent } = session.current();
  if (phase === "starting") return;
  const next = phase === "idle" || phase === "closing" ? "" : `${phase} ${silent}`;
  if (next === last) return;
  last = next;
  if (!next) {
    const ending = shown;
    shown = undefined;
    await ending?.end("immediate");
  } else if (shown) await shown.update(propsNow());
  else shown = recordingActivity.start(propsNow(), RECORDING_URL);
}

const refresh = (): void => {
  void show().catch(() => undefined);
};

function answer(target: string): void {
  if (target === "pause") session.pause();
  if (target === "resume") session.resume();
  if (target === "finish") void session.finish(t("interruptedWarning"));
}

export function watchRecordingActivity(): () => void {
  if (!session.busy()) {
    for (const old of recordingActivity.getInstances()) void old.end("immediate");
  }
  const taps = addUserInteractionListener(({ target }) => {
    answer(target);
  });
  const stop = session.subscribe(refresh);
  return () => {
    taps.remove();
    stop();
  };
}
