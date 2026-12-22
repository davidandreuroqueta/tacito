import { requireOptionalNativeModule } from "expo";

export type Slice = { end: number; last: boolean; peak: number };

export type MeetingAudio = {
  seconds(source: string): Promise<number>;
  archive(source: string, destination: string): Promise<void>;
  slice(source: string, destination: string, start: number, longest: number): Promise<Slice>;
  allowHaptics(): Promise<void>;
  setInBackup(path: string, included: boolean): Promise<void>;
};

export const meetingAudio = requireOptionalNativeModule<MeetingAudio>("MeetingAudio");
