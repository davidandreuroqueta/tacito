import type { Slicer } from "@/transcription/transcribe";

export const canTranscribe = (): boolean => false;
export const slice: Slicer = () => Promise.reject(new Error("there is no speech recognition on the web"));
export const listen = (): Promise<string | undefined> => Promise.resolve(undefined);
export const interrupt = (): Promise<void> => Promise.resolve();
export const letGo = (): Promise<void> => Promise.resolve();
