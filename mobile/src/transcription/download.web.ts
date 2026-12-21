import type { ModelState } from "@/transcription/download";

const READY: ModelState = { kind: "ready" };

export const modelState = (): ModelState => READY;
export const onModelChange = (): (() => void) => () => undefined;
export const downloadModel = (): Promise<void> => Promise.resolve();
export const cancelDownload = (): void => undefined;
export const removeModel = (): void => undefined;
