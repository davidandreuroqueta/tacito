import { useState } from "react";
import { t } from "@/i18n/texts";
import { marked, withoutParagraph, writtenAt, type Paragraph } from "@/meetings/notes";
import { library } from "@/state/app";

const EMPTY: Paragraph[] = [{ t: 0, text: "" }];

function savedNotes(folder: string): Paragraph[] {
  const saved = library.notes(folder);
  return saved.length > 0 ? saved : EMPTY;
}

export type Notes = {
  paragraphs: Paragraph[];
  write: (index: number, text: string) => void;
  remove: (index: number) => void;
  mark: () => void;
};

export function useNotes(folder: string, now: () => number): Notes {
  const [paragraphs, setParagraphs] = useState(() => savedNotes(folder));
  const change = (next: Paragraph[]): void => {
    const kept = next.length > 0 ? next : EMPTY;
    setParagraphs(kept);
    library.saveNotes(folder, kept);
  };
  return {
    paragraphs,
    write: (index, text) => {
      change(writtenAt(paragraphs, index, text, now()));
    },
    remove: (index) => {
      change(withoutParagraph(paragraphs, index));
    },
    mark: () => {
      change(marked(paragraphs, t("marked"), now()));
    },
  };
}
