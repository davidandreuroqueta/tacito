import { File, Paths } from "expo-file-system";
import { initParakeet, type ParakeetContext } from "whisper.rn/index";
import { meetingAudio } from "@modules/meeting-audio";
import { phoneFiles } from "@/files/phoneFiles";
import { MODEL } from "@/transcription/model";
import type { Slicer } from "@/transcription/transcribe";

const THREADS = 4;

let context: Promise<ParakeetContext> | undefined;
let stopCurrent: (() => Promise<void>) | undefined;

export function canTranscribe(): boolean {
  return meetingAudio !== null;
}

const part = new File(Paths.cache, "slice.wav");

export const slice: Slicer = async (source, start, longest) => {
  if (!meetingAudio) throw new Error("this build has no audio module");
  const wav = part.uri;
  return { wav, ...(await meetingAudio.slice(source, wav, start, longest)) };
};

export async function listen(wav: string): Promise<string | undefined> {
  context ??= initParakeet({ filePath: phoneFiles.uri(MODEL.path), useGpu: true });
  const { stop, promise } = (await context).transcribe(wav, { maxThreads: THREADS });
  stopCurrent = stop;
  try {
    const { isAborted, result } = await promise;
    return isAborted ? undefined : result;
  } finally {
    stopCurrent = undefined;
  }
}

export async function interrupt(): Promise<void> {
  await stopCurrent?.();
}

export async function letGo(): Promise<void> {
  const loaded = context;
  context = undefined;
  if (part.exists) part.delete();
  await (await loaded)?.release();
}
