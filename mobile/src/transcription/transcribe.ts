import { asList, asNumber, asObject, asText } from "@/files/files";
import { AUDIO_FILE, type Library } from "@/meetings/library";
import { turnsOf, type Passage } from "@/meetings/transcript";
import { MODEL } from "@/transcription/model";

export const LONGEST_SLICE = 30;
const SILENCE = 0.004;

export type Slicer = (
  source: string,
  start: number,
  longest: number,
) => Promise<{ wav: string; end: number; last: boolean; peak: number }>;

export type Speech = (wav: string) => Promise<string | undefined>;

export type Tools = { slice: Slicer; listen: Speech; keepGoing: () => boolean };

export type Outcome = "finished" | "paused";

type Progress = { through: number; passages: Passage[] };

function progressIn(value: unknown): Progress {
  const partial = asObject(value);
  return {
    through: asNumber(partial.through),
    passages: asList(partial.passages)
      .map(asObject)
      .map((item) => ({ start: asNumber(item.start), end: asNumber(item.end), text: asText(item.text) })),
  };
}

export async function transcribe(
  library: Library,
  folder: string,
  speaker: string,
  tools: Tools,
  onProgress: (seconds: number) => void,
): Promise<Outcome> {
  const source = library.files.uri(library.path(folder, AUDIO_FILE));
  const { through, passages } = progressIn(library.partial(folder));
  let start = through;
  for (;;) {
    onProgress(start);
    if (!tools.keepGoing()) return "paused";
    const part = await tools.slice(source, start, LONGEST_SLICE);
    const text = part.peak > SILENCE ? await tools.listen(part.wav) : "";
    if (text === undefined) return "paused";
    if (text.trim()) passages.push({ start, end: part.end, text: text.trim() });
    if (part.last || part.end <= start) break;
    start = part.end;
    library.savePartial(folder, { through: start, passages });
  }
  library.transcribed(folder, turnsOf(passages, speaker), MODEL.engine);
  return "finished";
}
