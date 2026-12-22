import { asObject, readJson, writeJson, type Files, type Json } from "@/files/files";
import { meetingOf, newMeta, type Meeting, type NewMeeting, type Send } from "@/meetings/meta";
import { folderName, isoLocal } from "@/meetings/names";
import { notesDocument, notesText, paragraphsOf, type Paragraph } from "@/meetings/notes";
import { summaryIn, type Summary } from "@/meetings/summary";
import { turnsIn, wordsIn, type Turn } from "@/meetings/transcript";

export const MEETINGS = "meetings";
export const AUDIO_FILE = "room.m4a";
const PARTIAL = "transcript.partial.json";
const SUMMARY = "summary.json";
const DAY_MS = 86_400_000;
export const DAYS_KEPT = 30;

type Listener = () => void;

export class Library {
  private listeners = new Set<Listener>();
  private known: Map<string, Meeting> | undefined;
  private sorted: Meeting[] | undefined;
  private thrown: Meeting[] | undefined;

  constructor(readonly files: Files) {}

  readonly subscribe = (listener: Listener): (() => void) => {
    this.listeners.add(listener);
    return () => this.listeners.delete(listener);
  };

  readonly meetings = (): Meeting[] => {
    this.sorted ??= [...this.all().values()]
      .filter((meeting) => !meeting.deletedAt)
      .sort((one, other) => Date.parse(other.start) - Date.parse(one.start));
    return this.sorted;
  };

  readonly deleted = (): Meeting[] => {
    this.thrown ??= [...this.all().values()]
      .filter((meeting) => meeting.deletedAt)
      .sort((one, other) => Date.parse(other.deletedAt) - Date.parse(one.deletedAt));
    return this.thrown;
  };

  meeting(folder: string): Meeting | undefined {
    return this.all().get(folder);
  }

  path(folder: string, file: string): string {
    return `${MEETINGS}/${folder}/${file}`;
  }

  begin(start: Date, meeting: Omit<NewMeeting, "start">): string {
    const base = folderName(start, meeting.title);
    let folder = base;
    for (let number = 2; this.files.exists(`${MEETINGS}/${folder}`); number += 1)
      folder = `${base}-${number}`;
    this.files.makeFolder(`${MEETINGS}/${folder}`);
    this.save(folder, newMeta({ ...meeting, start: isoLocal(start) }));
    return folder;
  }

  recorded(folder: string, seconds: number, warnings: string[] = []): void {
    const started = Date.parse(this.meeting(folder)?.start ?? "");
    this.change(folder, {
      state: "recorded",
      duration_s: Math.round(seconds),
      end: isoLocal(new Date(started + seconds * 1000)),
      audio: [AUDIO_FILE],
      warnings,
    });
  }

  transcribed(folder: string, turns: Turn[], engine: string): void {
    if (!this.meeting(folder)) return;
    writeJson(this.files, this.path(folder, "transcript.json"), turns);
    this.files.remove(this.path(folder, PARTIAL));
    this.change(folder, {
      state: "transcribed",
      engine,
      transcribed_at: isoLocal(new Date()),
      turns: turns.length,
      words: wordsIn(turns),
      error: undefined,
    });
  }

  failed(folder: string, error: string): void {
    this.change(folder, { state: "error", error });
  }

  retry(folder: string): void {
    const state = this.files.exists(this.path(folder, AUDIO_FILE)) ? "recorded" : "recording";
    this.change(folder, { state, error: undefined });
  }

  rename(folder: string, title: string): void {
    const typed = title.trim();
    if (typed && typed !== this.meeting(folder)?.title)
      this.change(folder, { title: typed, title_source: "you" });
  }

  moveToProject(folder: string, project: string): void {
    this.change(folder, { project });
  }

  renameProject(before: string, after: string): void {
    for (const { folder } of this.meetings().filter((meeting) => meeting.project === before)) {
      this.moveToProject(folder, after);
    }
  }

  sent(folder: string, send: Send): void {
    const sends = asObject(this.meta(folder).sends);
    this.change(folder, { sends: { ...sends, sharepoint: { hook: 0, ...send } } });
  }

  turns(folder: string): Turn[] {
    return turnsIn(readJson(this.files, this.path(folder, "transcript.json")));
  }

  partial(folder: string): unknown {
    return readJson(this.files, this.path(folder, PARTIAL));
  }

  savePartial(folder: string, value: unknown): void {
    if (this.meeting(folder)) writeJson(this.files, this.path(folder, PARTIAL), value);
  }

  notes(folder: string): Paragraph[] {
    const path = this.path(folder, "notes.md");
    const text = this.files.exists(path) ? this.files.readText(path) : "";
    return paragraphsOf(text, readJson(this.files, this.path(folder, "notes.json")));
  }

  saveNotes(folder: string, paragraphs: Paragraph[]): void {
    this.files.writeText(this.path(folder, "notes.md"), notesText(paragraphs));
    writeJson(this.files, this.path(folder, "notes.json"), notesDocument(paragraphs));
  }

  summary(folder: string): Summary | undefined {
    return summaryIn(readJson(this.files, this.path(folder, SUMMARY)));
  }

  summarized(folder: string, summary: Summary): void {
    if (!this.meeting(folder)) return;
    writeJson(this.files, this.path(folder, SUMMARY), { version: 1, ...summary });
    const untitled = this.meta(folder).title_source === "default";
    this.change(folder, untitled && summary.title ? { title: summary.title, title_source: "summary" } : {});
  }

  throwAway(folder: string, now = new Date()): void {
    this.setDeleted(folder, isoLocal(now));
  }

  recover(folder: string): void {
    this.setDeleted(folder, undefined);
  }

  daysLeft({ deletedAt }: Meeting, now = new Date()): number {
    return Math.max(0, Math.ceil(DAYS_KEPT - (now.getTime() - Date.parse(deletedAt)) / DAY_MS));
  }

  remove(folder: string): void {
    this.files.remove(`${MEETINGS}/${folder}`);
    this.all().delete(folder);
    this.changed();
  }

  meta(folder: string): Json {
    return asObject(readJson(this.files, this.path(folder, "meta.json")));
  }

  private all(): Map<string, Meeting> {
    this.known ??= new Map(
      this.files
        .list(MEETINGS)
        .map((folder) => folder.normalize("NFC"))
        .map((folder) => meetingOf(folder, this.meta(folder)))
        .filter((meeting) => meeting !== undefined)
        .map((meeting) => [meeting.folder, meeting]),
    );
    return this.known;
  }

  private change(folder: string, values: Json): void {
    if (this.meeting(folder)) this.save(folder, { ...this.meta(folder), ...values });
  }

  private setDeleted(folder: string, at: string | undefined): void {
    this.change(folder, { phone: { ...asObject(this.meta(folder).phone), deleted_at: at } });
  }

  private save(folder: string, meta: Json): void {
    writeJson(this.files, this.path(folder, "meta.json"), meta);
    const meeting = meetingOf(folder, meta);
    if (meeting) this.all().set(folder, meeting);
    this.changed();
  }

  private changed(): void {
    this.sorted = undefined;
    this.thrown = undefined;
    for (const listener of this.listeners) listener();
  }
}
