import type { Meeting } from "./meetings";
import { folded, isMe, isSame, withoutParentheses, words } from "./people";
import { type Fields, fields, number, rows, text, texts } from "./read";
import type { MeetingSummary } from "./summary";

export type Person = {
  name: string;
  email?: string | undefined;
  meetings: number;
  last?: string | undefined;
  knownVoice: boolean;
  invitedToday: boolean;
};
export type PersonMeeting = { folder: string; date: string; title: string };
export type OpenTask = {
  text: string;
  owner?: string | undefined;
  date?: string | undefined;
  title?: string | undefined;
  folder?: string | undefined;
};
export type ProfileTask = OpenTask & { key: string; id?: number | undefined; done: boolean };
export type Profile = {
  seenAs: string[];
  total: number;
  first?: string | undefined;
  meetings: PersonMeeting[];
  tasks: OpenTask[];
};
type Group = Person & { variants: string[] };
type Attendance = Pick<Meeting, "date" | "participants">;
type Known = { invited: string[]; voices: string[]; me: string };

function isEmail(name: string): boolean {
  return name.includes("@");
}

function hasName(name: string): boolean {
  const base = withoutParentheses((name.split("@")[0] ?? "").replace(/[._+-]/g, " "));
  return words(base).some((word) => word.length >= 2 && !/^\d+$/.test(word));
}

function create(name: string): Group {
  return {
    name: isEmail(name) ? name : withoutParentheses(name),
    email: isEmail(name) ? name : undefined,
    meetings: 0,
    knownVoice: false,
    invitedToday: false,
    variants: [],
  };
}

function join(groups: Group[], raw: string, me: string): Group | undefined {
  const name = raw.trim();
  if (!hasName(name) || isMe(name, me)) return undefined;
  let group = groups.find((group) => group.variants.some((variant) => isSame(variant, name)));
  if (!group) {
    group = create(name);
    groups.push(group);
  }
  const clean = withoutParentheses(name);
  if (isEmail(group.name) && !isEmail(clean)) group.name = clean;
  if (isEmail(name)) group.email ??= name;
  if (!group.variants.includes(name)) group.variants.push(name);
  return group;
}

function order(first: Person, second: Person): number {
  if (first.invitedToday !== second.invitedToday) return first.invitedToday ? -1 : 1;
  return second.meetings - first.meetings || first.name.localeCompare(second.name);
}

export function directory(attendances: Attendance[], known: Known): Person[] {
  const groups: Group[] = [];
  for (const { date, participants } of attendances) {
    const present = new Set(participants.map((name) => join(groups, name, known.me)));
    for (const group of present) {
      if (!group) continue;
      group.meetings += 1;
      if ((group.last ?? "") < date) group.last = date;
    }
  }
  for (const name of known.invited) {
    const group = join(groups, name, known.me);
    if (group) group.invitedToday = true;
  }
  for (const name of known.voices) {
    const group = join(groups, name, known.me);
    if (group) group.knownVoice = true;
  }
  return groups
    .map(({ name, email, meetings, last, knownVoice, invitedToday }) => ({
      name,
      email,
      meetings,
      last,
      knownVoice,
      invitedToday,
    }))
    .sort(order);
}

export function matching(people: Person[], query: string): Person[] {
  const wanted = words(query);
  return people.filter((person) => {
    const searchable = folded(`${person.name} ${person.email ?? ""}`);
    return wanted.every((word) => searchable.includes(word));
  });
}

function readOpenTask(row: Fields): OpenTask {
  return {
    text: text(row["text"]) ?? "",
    owner: text(row["owner"]) || undefined,
    date: text(row["date"]),
    title: text(row["title"]),
    folder: text(row["folder"]),
  };
}

export function readProfile(value: unknown): Profile {
  const profile = fields(value);
  const meetings = rows(profile["meetings"]).map((row) => ({
    folder: text(row["folder"]) ?? "",
    date: text(row["date"]) ?? "",
    title: text(row["title"]) ?? "",
  }));
  return {
    seenAs: texts(profile["seen_as"]),
    total: number(profile["total_meetings"]) ?? meetings.length,
    first: text(profile["first"]),
    meetings,
    tasks: rows(profile["open_tasks"]).map(readOpenTask),
  };
}

export function profileTask(task: OpenTask, summary: MeetingSummary | undefined): ProfileTask {
  const stored = summary?.tasks.find((candidate) => candidate.text.trim() === task.text.trim());
  const key = `${task.folder ?? ""}#${task.text}`;
  return { ...task, key, id: stored?.id, done: stored?.done ?? false };
}
