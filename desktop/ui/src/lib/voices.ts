import { t } from "./l10n";
import { isSame } from "./people";
import { fields, list, number, rows, text, texts } from "./read";
import type { AudioFiles, Cue } from "./transcript";

export type Voice = {
  id: string;
  track: string;
  name?: string | undefined;
  source?: string | undefined;
  similarity?: number | undefined;
  seconds: number;
  sample: number[];
};
export type VoicesFile = { invitees: string[]; voices: Voice[] };

const LONGEST_SAMPLE = 8;
const SHORTEST_SAMPLE = 2;
const USUAL_SAMPLE = 5;

export function readVoices(value: unknown): VoicesFile | undefined {
  const file = fields(value);
  if (!Array.isArray(file["voices"])) return undefined;
  const voices = rows(file["voices"]).flatMap((row) => {
    const id = text(row["id"]);
    if (id === undefined) return [];
    return [
      {
        id,
        track: text(row["track"]) ?? "others",
        name: text(row["name"]) || undefined,
        source: text(row["source"]),
        similarity: number(row["similarity"]),
        seconds: number(row["seconds"]) ?? 0,
        sample: list(row["sample"]).filter((at): at is number => typeof at === "number"),
      },
    ];
  });
  return { invitees: texts(file["invitees"]), voices };
}

export function sampleOf(voice: Voice, files: AudioFiles): Cue | undefined {
  const file = files[voice.track];
  if (!file) return undefined;
  const start = Math.max(0, voice.sample[0] ?? 0);
  const end = voice.sample[1] ?? start + USUAL_SAMPLE;
  return { file, start, seconds: Math.min(LONGEST_SAMPLE, Math.max(end - start, SHORTEST_SAMPLE)) };
}

export function voiceNamed(name: string, voices: Voice[]): Voice | undefined {
  return voices.find((voice) => voice.name !== undefined && isSame(name, voice.name));
}

export function changes(voices: Voice[], typed: Record<string, string>): Record<string, string> {
  const changed: Record<string, string> = {};
  for (const voice of voices) {
    const current = voice.name ?? "";
    const name = (typed[voice.id] ?? current).split(/\s+/).filter(Boolean).join(" ");
    if (name !== current || (name && voice.source !== "manual")) changed[voice.id] = name;
  }
  return changed;
}

export function sourceLabel(voice: Voice): string {
  if (!voice.name) return t("No name");
  if (voice.source === "calendar") return t("From the calendar");
  if (voice.source !== "known") return t("Set by you");
  return voice.similarity === undefined
    ? t("Recognized")
    : t("Recognized (%lld %%)", Math.round(voice.similarity * 100));
}

export function spoken(seconds: number): string {
  const total = Math.round(seconds);
  return total >= 60 ? t("%lld min %lld s", Math.trunc(total / 60), total % 60) : t("%lld s", total);
}
