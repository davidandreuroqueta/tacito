import {
  type MeetingSend,
  type SendAction,
  meetingActions,
  meetingKey,
  readSends,
  taskActions,
  taskKey,
} from "../lib/actions";
import {
  type Brief,
  type Goal,
  type Timing,
  TwoThirdsNotice,
  hasBrief,
  readBrief,
  timing,
} from "../lib/before";
import { call, reason, tell } from "../lib/bridge";
import { type Card, readCards } from "../lib/cards";
import { type EmailDraft, emailText, mailto, readEmail, recipients } from "../lib/email";
import { t } from "../lib/l10n";
import { type LiveAnswer, answerKey, readAnswers } from "../lib/live";
import { type Fields, fields, flag, text, texts } from "../lib/read";
import { type MeetingSummary, readSummary, readTask } from "../lib/summary";
import {
  type AudioFiles,
  type Cue,
  type Turn,
  audioStart,
  cueOf,
  lineAt,
  readLines,
} from "../lib/transcript";
import { type ProjectPicker, pickerOf } from "./project.svelte";

export type Jump = "summary" | "tasks" | "email";
const COPIED_MS = 2000;
const LONGEST_CLIP = 60;

export class MeetingPanel {
  folder = $state<string>();
  meta = $state.raw<Fields>({});
  notes = $state("");
  timing = $state.raw<Timing>();
  now = $state.raw(new Date());
  brief = $state.raw<Brief>();
  briefLoading = $state(false);
  briefError = $state<string>();
  goals = $state<Goal[]>([]);
  goalsError = $state<string>();
  goalsNotice = $state(false);
  summary = $state<MeetingSummary>();
  summaryMarkdown = $state<string>();
  hasTranscript = $state(false);
  lines = $state.raw<Turn[]>([]);
  answers = $state.raw<LiveAnswer[]>([]);
  cards = $state.raw<Card[]>([]);
  livePanelFile = $state.raw<unknown>();
  playing = $state<string>();
  busy = $state<string[]>([]);
  error = $state<string>();
  email = $state<EmailDraft>();
  copied = $state(false);
  jump = $state<Jump>();
  taskActions = $state.raw<SendAction[]>([]);
  meetingActions = $state.raw<SendAction[]>([]);
  sends = $state.raw<Record<string, MeetingSend>>({});
  project = $state.raw<ProjectPicker>();
  me = "";

  pendingGoals = $derived(this.goals.filter((goal) => !goal.covered && goal.text.trim()));
  hasSummary = $derived(this.summary !== undefined || this.summaryMarkdown !== undefined);
  processedCards = $derived(
    this.cards.filter((card) => ["meeting.processed", "meeting.send"].includes(card.event)),
  );
  liveCards = $derived(this.cards.filter((card) => card.event === "live.segments"));

  private audio: AudioFiles = {};
  private notice = new TwoThirdsNotice();
  private goalsEdited = false;

  async load(folder: string): Promise<Fields | undefined> {
    const fresh = folder !== this.folder;
    if (fresh) this.reset(folder);
    const read = fields(await call("meeting.read", { folder }));
    if (this.folder !== folder) return undefined;
    this.receive(read);
    return read;
  }

  receive(read: Record<string, unknown>): void {
    this.meta = fields(read["meta"]);
    const event = fields(this.meta["event"]);
    this.timing = timing(event["start"], event["end"]);
    this.notes = text(read["notes"]) ?? "";
    this.audio = fields(read["audio"]) as AudioFiles;
    this.hasTranscript = flag(read["has_transcript"]);
    this.lines = readLines(read["transcript"], this.me);
    this.summary = readSummary(read["summary"]);
    this.summaryMarkdown = text(read["summary_markdown"])?.trim() || undefined;
    this.answers = readAnswers(read["answers"]);
    this.cards = readCards(read["live_cards"]);
    this.livePanelFile = read["live_panel"];
    this.sends = readSends(this.meta);
    this.project = pickerOf(this.project, read);
    this.receiveBrief(readBrief(read["brief"]));
    const draft = this.email ? undefined : readEmail(text(read["email"]) ?? "");
    if (draft) this.email = { ...draft, to: recipients(event["attendees"], this.me) };
  }

  addAnswer(answer: LiveAnswer): void {
    const known = new Set(this.answers.map(answerKey));
    if (!known.has(answerKey(answer))) this.answers = [answer, ...this.answers];
  }

  private receiveBrief(brief: Brief | undefined): void {
    this.brief = hasBrief(brief) ? brief : undefined;
    if (!this.goalsEdited) this.goals = brief?.goals ?? [];
  }

  reset(folder: string | undefined): void {
    if (this.playing) this.stop();
    this.folder = folder;
    this.notice = new TwoThirdsNotice();
    this.goalsEdited = false;
    this.goalsNotice = false;
    this.error = undefined;
    this.briefError = undefined;
    this.briefLoading = false;
    this.jump = undefined;
    this.email = undefined;
    this.busy = [];
  }

  heartbeat(now: Date, recording: boolean): void {
    this.now = now;
    if (recording) this.reviewGoals();
    else this.goalsNotice = false;
  }

  private reviewGoals(): void {
    this.notice.review(this.now, this.timing, this.pendingGoals.length);
    this.goalsNotice = this.notice.visible;
  }

  closeNotice(): void {
    this.notice.close();
    this.goalsNotice = false;
  }

  saveGoals(): void {
    this.goalsEdited = true;
    tell("notes.goals", { folder: this.folder, goals: $state.snapshot(this.goals) });
    this.reviewGoals();
  }

  receivePlugins(listed: unknown): void {
    this.taskActions = taskActions(listed);
    this.meetingActions = meetingActions(listed);
  }

  isBusy(key: string): boolean {
    return this.busy.includes(key);
  }

  private async during<T>(
    key: string,
    work: () => Promise<T>,
    failed: (why: string) => string,
  ): Promise<T | undefined> {
    const folder = this.folder;
    if (this.isBusy(key)) return undefined;
    this.busy.push(key);
    this.error = undefined;
    try {
      const done = await work();
      return this.folder === folder ? done : undefined;
    } catch (problem) {
      if (this.folder === folder) this.error = failed(reason(problem));
      return undefined;
    } finally {
      if (this.folder === folder) this.busy = this.busy.filter((other) => other !== key);
    }
  }

  async markTask(id: number, done: boolean): Promise<void> {
    const task = this.summary?.tasks.find((task) => task.id === id);
    if (!task) return;
    const before = task.done;
    task.done = done;
    const answer = await this.during(
      `task-${id}`,
      () => call("meeting.task", { folder: this.folder, id, done }),
      (why) => t("I could not mark the task: %@", why),
    );
    const updated = readTask(fields(answer)["task"]);
    const position = this.summary?.tasks.findIndex((task) => task.id === id) ?? -1;
    if (updated && this.summary && position >= 0) this.summary.tasks[position] = updated;
    else if (this.error) task.done = before;
  }

  async sendTasks(action: SendAction, ids: number[]): Promise<void> {
    const key = ids.length === 1 ? `${taskKey(action)}-${ids[0]}` : taskKey(action);
    const given = { folder: this.folder, plugin: action.plugin, hook: action.hook, ids };
    await this.during(
      key,
      () => call("meeting.send", given),
      (why) => `${action.label}: ${why}`,
    );
  }

  async sendMeeting(action: SendAction): Promise<void> {
    const given = { folder: this.folder, plugin: action.plugin, hook: action.hook };
    await this.during(
      meetingKey(action),
      () => call("meeting.deliver", given),
      (why) => `${action.label}: ${why}`,
    );
  }

  async writeEmail(): Promise<void> {
    const written = await this.during(
      "email",
      () => call("meeting.email", { folder: this.folder }),
      (why) => t("I could not write the draft: %@", why),
    );
    if (written === undefined) return;
    const draft = fields(written);
    this.email = {
      subject: text(draft["subject"]) ?? "",
      body: text(draft["body"]) ?? "",
      to: texts(draft["to"]),
    };
  }

  private saveEmail(draft: EmailDraft): void {
    tell("email.save", { folder: this.folder, text: emailText(draft) });
  }

  async copyEmail(): Promise<void> {
    if (!this.email) return;
    this.saveEmail(this.email);
    await navigator.clipboard.writeText(this.email.body);
    this.copied = true;
    setTimeout(() => (this.copied = false), COPIED_MS);
  }

  openEmail(): void {
    if (!this.email) return;
    this.saveEmail(this.email);
    tell("open.url", { url: mailto(this.email) });
  }

  playAt(seconds: number, key: string): void {
    const line = lineAt(seconds, this.lines);
    if (line) {
      this.playTurn(line, key);
      return;
    }
    const file = this.audio["others"];
    if (file) void this.play({ file, start: audioStart(seconds), seconds: LONGEST_CLIP }, key);
    else this.error = t("I cannot find the others' audio (others.m4a) in the folder.");
  }

  playTurn(turn: Turn, key: string): void {
    const cue = cueOf(turn, this.audio);
    if (cue) void this.play(cue, key);
    else this.error = t("I cannot find the audio of this meeting in its folder.");
  }

  private async play(cue: Cue, key: string): Promise<void> {
    this.playing = key;
    try {
      await call("clip.play", { folder: this.folder, ...cue, key });
      this.error = undefined;
    } catch (problem) {
      this.playing = undefined;
      this.error = t("I cannot play %@: %@", cue.file, reason(problem));
    }
  }

  stop(): void {
    this.playing = undefined;
    tell("clip.stop");
  }

  clipChanged(key: string | null): void {
    if (key === null || key !== this.playing) this.playing = undefined;
  }
}
