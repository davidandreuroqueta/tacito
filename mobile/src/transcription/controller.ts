import { activateKeepAwakeAsync, deactivateKeepAwake } from "expo-keep-awake";
import { AppState } from "react-native";
import { library, session, summaries } from "@/state/app";
import { canTranscribe, interrupt, letGo, listen, slice } from "@/transcription/engine";
import { modelState, onModelChange } from "@/transcription/download";
import { TranscriptionQueue } from "@/transcription/queue";
import { transcribe } from "@/transcription/transcribe";

const ROOM = "Room";
const AWAKE = "transcribing";

const allowed = (): boolean =>
  canTranscribe() && modelState().kind === "ready" && AppState.currentState === "active" && !session.busy();

export const queue = new TranscriptionQueue(
  library,
  async (folder, onProgress) => {
    const outcome = await transcribe(
      library,
      folder,
      ROOM,
      { slice, listen, keepGoing: allowed },
      onProgress,
    );
    if (outcome === "finished") void summaries.write(folder);
    return outcome;
  },
  allowed,
);

let working = false;

async function work(): Promise<void> {
  if (working) return;
  working = true;
  await activateKeepAwakeAsync(AWAKE);
  try {
    while (allowed() && queue.waiting()) await queue.run();
  } finally {
    working = false;
    await deactivateKeepAwake(AWAKE);
    await letGo();
  }
}

export function transcribePending(): void {
  if (!allowed()) void interrupt();
  else if (queue.waiting()) void work();
}

export function watchForTranscriptions(): () => void {
  const changes = AppState.addEventListener("change", transcribePending);
  const stops = [
    library.subscribe(transcribePending),
    session.subscribe(transcribePending),
    onModelChange(transcribePending),
  ];
  transcribePending();
  return () => {
    changes.remove();
    for (const stop of stops) stop();
  };
}
