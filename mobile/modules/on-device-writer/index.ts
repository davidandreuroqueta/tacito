import { requireOptionalNativeModule } from "expo";
import type { Digest, Extract } from "@/summary/summarize";

export type Availability = "ready" | "off" | "downloading" | "unsupported";

export type OnDeviceWriter = {
  availability(language: string): Availability;
  read(text: string, language: string): Promise<Extract>;
  write(notes: string, language: string): Promise<Digest>;
};

export const onDeviceWriter = requireOptionalNativeModule<OnDeviceWriter>("OnDeviceWriter");
