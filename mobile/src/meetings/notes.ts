import { asList, asNumber, asObject, asText } from "@/files/files";

export type Paragraph = { t: number; text: string };

export function writtenAt(paragraphs: Paragraph[], index: number, text: string, at: number): Paragraph[] {
  const previous = paragraphs[index];
  const lines = text.split("\n").map((line, offset) => ({
    t: offset === 0 && previous?.text.trim() ? previous.t : at,
    text: line,
  }));
  return [...paragraphs.slice(0, index), ...lines, ...paragraphs.slice(index + 1)];
}

export function withoutParagraph(paragraphs: Paragraph[], index: number): Paragraph[] {
  return paragraphs.filter((_, position) => position !== index);
}

export function marked(paragraphs: Paragraph[], text: string, at: number): Paragraph[] {
  const written = paragraphs.at(-1)?.text.trim() ? paragraphs : paragraphs.slice(0, -1);
  return [...written, { t: at, text }, { t: 0, text: "" }];
}

export function notesText(paragraphs: Paragraph[]): string {
  return paragraphs.map((paragraph) => paragraph.text).join("\n");
}

export function notesDocument(paragraphs: Paragraph[]): unknown {
  return { version: 1, paragraphs: paragraphs.filter((paragraph) => paragraph.text.trim()) };
}

export function paragraphsOf(text: string, document: unknown): Paragraph[] {
  const times = new Map(
    asList(asObject(document).paragraphs).map((item) => [
      asText(asObject(item).text),
      asNumber(asObject(item).t),
    ]),
  );
  return text ? text.split("\n").map((line) => ({ t: times.get(line) ?? 0, text: line })) : [];
}
