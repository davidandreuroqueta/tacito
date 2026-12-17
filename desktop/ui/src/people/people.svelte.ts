import { call, on, reason, tell } from "../lib/bridge";
import { desktop } from "../lib/desktop.svelte";
import {
  type Person,
  type Profile,
  type ProfileTask,
  directory,
  matching,
  profileTask,
  readProfile,
} from "../lib/directory";
import { dayKey } from "../lib/format";
import { t } from "../lib/l10n";
import { readMeetings, readUpcoming } from "../lib/meetings";
import { isSame } from "../lib/people";
import { type Fields, fields, number, text } from "../lib/read";
import { readSummary } from "../lib/summary";
import type { AudioFiles, Cue } from "../lib/transcript";
import { readVoices, sampleOf, voiceNamed } from "../lib/voices";

const SAMPLE = "person";
const MOST_MEETINGS = 500;

export class People {
  all = $state.raw<Person[]>([]);
  filter = $state("");
  loading = $state(false);
  error = $state("");
  selected = $state.raw<Person>();
  profile = $state.raw<Profile>();
  reading = $state(false);
  profileError = $state("");
  tasks = $state<ProfileTask[]>([]);
  samples = $state(0);
  sample = $state.raw<Cue & { folder: string }>();
  withVoices = $state.raw<string[]>([]);
  playing = $state(false);
  visible = $derived(matching(this.all, this.filter));

  follow(): () => void {
    return on("clip", (data) => (this.playing = fields(data)["key"] === SAMPLE));
  }

  private invited(): string[] {
    const now = new Date();
    const today = readUpcoming(desktop.upcoming).filter((event) => dayKey(event.start) === dayKey(now));
    return today.flatMap((event) => event.participants);
  }

  async refresh(): Promise<void> {
    if (this.loading) return;
    this.loading = true;
    try {
      const [listed, known] = await Promise.all([
        call("meetings.list", { count: MOST_MEETINGS }),
        this.knownVoices(),
      ]);
      const given = { invited: this.invited(), voices: Object.keys(known), me: desktop.me };
      this.all = directory(readMeetings(listed), given);
      this.error = this.all.length === 0 ? t("No meetings in the index yet.") : "";
    } catch (problem) {
      this.error = t("I could not read the meetings: %@", reason(problem));
    }
    this.loading = false;
  }

  private async knownVoices(): Promise<Fields> {
    return fields(await call("voices.known").catch(() => undefined));
  }

  async open(person: Person): Promise<void> {
    this.stop();
    this.selected = person;
    this.profile = undefined;
    this.profileError = "";
    this.tasks = [];
    this.sample = undefined;
    this.withVoices = [];
    this.samples = 0;
    this.reading = true;
    try {
      const [answer, known] = await Promise.all([
        call("meetings.person", { name: person.email ?? person.name }),
        this.knownVoices(),
      ]);
      const voice = Object.entries(known).find(([name]) => isSame(person.name, name));
      await this.complete(person, readProfile(answer), number(voice?.[1]) ?? 0);
    } catch (problem) {
      if (this.selected === person) this.profileError = reason(problem);
    }
    if (this.selected === person) this.reading = false;
  }

  private async complete(person: Person, profile: Profile, samples: number): Promise<void> {
    const folders = new Set([
      ...profile.meetings.map((meeting) => meeting.folder),
      ...profile.tasks.flatMap((task) => task.folder ?? []),
    ]);
    const read = new Map<string, Fields>();
    for (const folder of folders) {
      read.set(folder, fields(await call("meeting.read", { folder }).catch(() => undefined)));
      if (this.selected !== person) return;
    }
    const summaryOf = (folder = "") => readSummary(read.get(folder)?.["summary"]);
    this.samples = samples;
    this.tasks = profile.tasks.map((task) => profileTask(task, summaryOf(task.folder)));
    this.profile = profile;
    this.findVoice(person, profile, read);
  }

  private findVoice(person: Person, profile: Profile, read: Map<string, Fields>): void {
    const withVoices: string[] = [];
    for (const { folder } of profile.meetings) {
      const meeting = read.get(folder);
      const file = readVoices(meeting?.["voices"]);
      if (!file) continue;
      withVoices.push(folder);
      const voice = voiceNamed(person.name, file.voices);
      const cue = voice && sampleOf(voice, fields(meeting?.["audio"]) as AudioFiles);
      if (cue && !this.sample) this.sample = { ...cue, folder };
    }
    this.withVoices = withVoices;
  }

  back(): void {
    this.stop();
    this.selected = undefined;
  }

  async mark(key: string): Promise<void> {
    const task = this.tasks.find((task) => task.key === key);
    if (task?.id === undefined) return;
    const done = !task.done;
    task.done = done;
    try {
      const answer = fields(await call("meeting.task", { folder: task.folder, id: task.id, done }));
      task.done = fields(answer["task"])["done"] === true;
    } catch (problem) {
      task.done = !done;
      this.profileError = t("I could not mark the task: %@", reason(problem));
    }
  }

  async playSample(): Promise<void> {
    if (this.playing) {
      this.stop();
      return;
    }
    if (!this.sample) return;
    this.playing = true;
    try {
      await call("clip.play", { ...this.sample, key: SAMPLE });
    } catch (problem) {
      this.playing = false;
      this.profileError = reason(problem);
    }
  }

  stop(): void {
    if (this.playing) tell("clip.stop");
    this.playing = false;
  }
}

export const people = new People();

export function alsoKnownAs(person: Person, profile: Profile | undefined): string {
  const other = profile?.seenAs.find((name) => name !== person.name && name !== person.email);
  const parts = [person.email, other && t("also “%@”", other)].filter(Boolean);
  return parts.length > 0 ? parts.join(" · ") : t("No known email");
}

export function firstName(person: Person): string {
  return text(person.name.split(" ")[0]) ?? person.name;
}
