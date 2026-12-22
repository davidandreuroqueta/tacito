import { requireOptionalNativeModule } from "expo";

export type Slice = { end: number; last: boolean; peak: number };

export type RecordingNotice = { title: string; text: string; channel: string; since: number | null };

export type MeetingAudio = {
  seconds(source: string): Promise<number>;
  archive(source: string, destination: string): Promise<void>;
  slice(source: string, destination: string, start: number, longest: number): Promise<Slice>;
  allowHaptics(): Promise<void>;
  setInBackup(path: string, included: boolean): Promise<void>;
  takeLent?(lent: string, destination: string): Promise<string>;
  replaceNotice?(notice: RecordingNotice): boolean;
};

export const meetingAudio = requireOptionalNativeModule<MeetingAudio>("MeetingAudio");
