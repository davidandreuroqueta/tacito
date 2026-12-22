import { onDeviceWriter, type Availability } from "@modules/on-device-writer";
import { LANGUAGE_CODE } from "@/i18n/texts";
import type { Writer } from "@/summary/summarize";

export const writerState = (): Availability => onDeviceWriter?.availability(LANGUAGE_CODE) ?? "unsupported";

export function systemWriter(): Writer {
  const model = onDeviceWriter;
  if (!model) throw new Error("this build cannot write summaries");
  return {
    read: (text) => model.read(text, LANGUAGE_CODE),
    write: (notes) => model.write(notes, LANGUAGE_CODE),
  };
}
