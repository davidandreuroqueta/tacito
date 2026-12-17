import {
  AlarmClock,
  AudioLines,
  BadgeCheck,
  Bell,
  BookText,
  Calendar,
  CloudUpload,
  FileText,
  Folder,
  Hash,
  type IconNode,
  Info,
  Link,
  ListChecks,
  Mail,
  MessageSquareText,
  NotebookText,
  Puzzle,
  Quote,
  Radio,
  Send,
  SquarePen,
  Star,
  Sunrise,
  TextAlignStart,
  Zap,
} from "lucide";

const symbols: Record<string, IconNode> = {
  alarm: AlarmClock,
  bell: Bell,
  book: BookText,
  "books.vertical": BookText,
  calendar: Calendar,
  checklist: ListChecks,
  "doc.text": FileText,
  envelope: Mail,
  folder: Folder,
  "icloud.and.arrow.up": CloudUpload,
  link: Link,
  "note.text": NotebookText,
  number: Hash,
  paperplane: Send,
  star: Star,
  sunrise: Sunrise,
  "text.bubble": MessageSquareText,
  waveform: AudioLines,
};
const scopes: Record<string, IconNode> = {
  "meeting.meta": Info,
  summary: TextAlignStart,
  tasks: ListChecks,
  notes: SquarePen,
  transcript: Quote,
  segments: AudioLines,
};
const events: Record<string, IconNode> = {
  "meeting.processed": BadgeCheck,
  "meeting.send": Send,
  "task.send": Send,
  "live.segments": Radio,
  "brief.daily": Sunrise,
};

export function symbolIcon(symbol: string | undefined): IconNode {
  const parts = (symbol ?? "").split(".");
  const names = parts.map((_, index) => parts.slice(0, parts.length - index).join("."));
  return names.map((name) => symbols[name]).find(Boolean) ?? Puzzle;
}

export function scopeIcon(scope: string): IconNode {
  return scopes[scope] ?? Info;
}

export function eventIcon(event: string): IconNode {
  return events[event] ?? Zap;
}
