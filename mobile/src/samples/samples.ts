import type { Paragraph } from "@/meetings/notes";
import type { Summary } from "@/meetings/summary";
import type { Project } from "@/projects/projects";
import { SAMPLE_WORDS } from "@/samples/words";

export const SAMPLE_NAME = "Sam Taylor";

export const SAMPLE_PROJECTS: Project[] = [
  { id: "acme", name: "Acme", link: "https://example.sharepoint.com/:f:/s/acme/Meetings" },
  { id: "globex", name: "Globex", link: "https://example.sharepoint.com/:f:/s/globex/Meetings" },
  { id: "internal", name: SAMPLE_WORDS.internal, link: "" },
];

type Sample = {
  title: string;
  project: string;
  minutesAgo: number;
  seconds: number;
  notes: Paragraph[];
  turns: { start: number; end: number; text: string }[];
  summary?: Summary;
  sentAs?: string;
};

const SAID_FOR = 14;
const HOUR = 60;
const DAY = 24 * HOUR;

const [visit, kickoff, workshop, coffee] = SAMPLE_WORDS.titles;

const spoken = SAMPLE_WORDS.said.map(([start, text]) => ({ start, end: start + SAID_FOR, text }));

export const SAMPLE_MEETINGS: Sample[] = [
  {
    title: visit,
    project: "Acme",
    minutesAgo: 95,
    seconds: 2520,
    notes: SAMPLE_WORDS.notes.map(([at, text]) => ({ t: at, text })),
    turns: spoken,
    summary: { title: visit, ...SAMPLE_WORDS.summary },
  },
  { title: kickoff, project: "Globex", minutesAgo: 4 * HOUR, seconds: 1860, notes: [], turns: spoken },
  {
    title: workshop,
    project: "Globex",
    minutesAgo: DAY + HOUR,
    seconds: 3480,
    notes: [],
    turns: spoken,
    sentAs: SAMPLE_WORDS.sentAs,
  },
  { title: coffee, project: "", minutesAgo: DAY + 3 * HOUR, seconds: 840, notes: [], turns: spoken },
];
