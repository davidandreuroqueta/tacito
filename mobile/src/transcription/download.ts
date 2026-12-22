import { File, type DownloadTask } from "expo-file-system";
import { meetingAudio } from "@modules/meeting-audio";
import { phoneFiles } from "@/files/phoneFiles";
import { MODEL } from "@/transcription/model";

export type ModelState =
  | { kind: "missing"; error?: string }
  | { kind: "downloading"; share: number }
  | { kind: "checking" }
  | { kind: "ready" };

const listeners = new Set<() => void>();
let task: DownloadTask | undefined;
let state: ModelState = onDisk() ? { kind: "ready" } : { kind: "missing" };

function onDisk(): boolean {
  return phoneFiles.exists(MODEL.path) && phoneFiles.size(MODEL.path) === MODEL.bytes;
}

function set(next: ModelState): void {
  state = next;
  for (const listener of listeners) listener();
}

export const modelState = (): ModelState => state;

export function onModelChange(listener: () => void): () => void {
  listeners.add(listener);
  return () => listeners.delete(listener);
}

async function fetchModel(partial: File): Promise<void> {
  task = File.createDownloadTask(MODEL.url, partial, {
    sessionType: "background",
    onProgress: ({ bytesWritten }) => {
      set({ kind: "downloading", share: Math.min(1, bytesWritten / MODEL.bytes) });
    },
  });
  await task.downloadAsync();
  set({ kind: "checking" });
  if ((await partial.digest("SHA-256")).toLowerCase() !== MODEL.sha256)
    throw new Error("the download is damaged");
  partial.moveSync(new File(phoneFiles.uri(MODEL.path)), { overwrite: true });
  await meetingAudio?.setInBackup(phoneFiles.uri(MODEL.path), false);
}

export async function downloadModel(): Promise<void> {
  if (state.kind !== "missing") return;
  set({ kind: "downloading", share: 0 });
  phoneFiles.makeFolder("models");
  const partial = new File(phoneFiles.uri(`${MODEL.path}.part`));
  if (partial.exists) partial.delete();
  try {
    await fetchModel(partial);
    set({ kind: "ready" });
  } catch (error) {
    if (partial.exists) partial.delete();
    const cancelled = task?.state === "cancelled";
    set({
      kind: "missing",
      ...(!cancelled && { error: error instanceof Error ? error.message : String(error) }),
    });
  } finally {
    task = undefined;
  }
}

export function cancelDownload(): void {
  task?.cancel();
}

export function removeModel(): void {
  phoneFiles.remove(MODEL.path);
  set({ kind: "missing" });
}
