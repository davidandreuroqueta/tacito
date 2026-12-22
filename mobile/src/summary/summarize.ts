import { plain } from "@/meetings/search";
import type { Summary, Task } from "@/meetings/summary";
import type { Paragraph } from "@/meetings/notes";
import type { Turn } from "@/meetings/transcript";

export type Extract = { points: string[]; decisions: string[]; tasks: Task[] };
export type Digest = { title: string; overview: string; points: string[] };

export type Writer = {
  read: (text: string) => Promise<Extract>;
  write: (notes: string) => Promise<Digest>;
};

export const LONGEST_PART = 6000;

export function partsOf(lines: string[], longest = LONGEST_PART): string[] {
  const parts: string[] = [];
  for (const line of lines) {
    const last = parts.at(-1);
    const joined = last === undefined ? line : `${last}\n${line}`;
    if (last !== undefined && joined.length <= longest) parts[parts.length - 1] = joined;
    else parts.push(line);
  }
  return parts;
}

function once<Item>(items: Item[], text: (item: Item) => string): Item[] {
  const seen = new Set<string>();
  return items.filter((item) => {
    const key = plain(text(item))
      .replace(/[^a-z0-9]+/g, " ")
      .trim();
    if (!key || seen.has(key)) return false;
    seen.add(key);
    return true;
  });
}

function fitting(notes: string[], longest = LONGEST_PART): string {
  const every = Math.ceil(notes.join("\n").length / longest);
  return notes
    .filter((_, index) => index % Math.max(1, every) === 0)
    .join("\n")
    .slice(0, longest);
}

async function readAll(
  parts: string[],
  writer: Writer,
  onProgress: (share: number) => void,
): Promise<Extract[]> {
  const extracts: Extract[] = [];
  let failure: unknown;
  for (const [index, part] of parts.entries()) {
    onProgress(index / (parts.length + 1));
    try {
      extracts.push(await writer.read(part));
    } catch (error) {
      failure = error;
    }
  }
  if (extracts.length === 0) throw failure;
  return extracts;
}

export async function summarize(
  turns: Turn[],
  notes: Paragraph[],
  writer: Writer,
  onProgress: (share: number) => void,
): Promise<Summary> {
  const parts = partsOf(turns.map((turn) => turn.text));
  const extracts = await readAll(parts, writer, onProgress);
  onProgress(parts.length / (parts.length + 1));
  const written = notes.map((note) => note.text.trim()).filter(Boolean);
  const points = extracts.flatMap((extract) => extract.points);
  const decisions = once(
    extracts.flatMap((extract) => extract.decisions),
    (decision) => decision,
  );
  const tasks = once(
    extracts.flatMap((extract) => extract.tasks),
    (task) => task.what,
  );
  const digest = await writer.write(fitting([...written, ...points, ...decisions]));
  return { ...digest, decisions, tasks };
}
