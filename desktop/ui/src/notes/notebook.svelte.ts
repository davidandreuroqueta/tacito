import { SvelteSet } from "svelte/reactivity";
import { call, on, reason, tell } from "../lib/bridge";
import { desktop } from "../lib/desktop.svelte";
import { t } from "../lib/l10n";
import {
  type LiveAnswer,
  type LiveMode,
  type LivePanel,
  type Mention,
  NAMING_DURATION_MS,
  type PanelGroup,
  type PanelItem,
  answerKey,
  insertion,
  itemKey,
  latestMention,
  modeTitle,
  nextPanel,
  panelIsEmpty,
  quoteAnswer,
  quoteItem,
  readAnswer,
  readMentions,
  readPanel,
} from "../lib/live";
import { type Tab, initialTab, visibleTabs } from "../lib/notes";
import { fields, flag, list, number, text } from "../lib/read";
import { type Segment, type SpeakerFilter, merge, nextSince, readSegments } from "../lib/transcript";
import { MeetingPanel } from "../meeting/panel.svelte";

export type NotebookState = "recording" | "finished" | "loose";
export type Asking = { mode: LiveMode; question?: string | undefined };
export type Editor = {
  load: (content: string, times: number[]) => void;
  append: (content: string) => void;
  insertPicture: (path: string) => void;
  content: () => string;
  focus: () => void;
};

export class Notebook {
  panel = new MeetingPanel();
  state = $state<NotebookState>("loose");
  title = $state("");
  start = $state.raw(new Date());
  readOnly = $state(false);
  generation = $state(0);
  tab = $state<Tab>("notes");
  thinking = $state.raw<Asking>();
  liveError = $state.raw<{ title: string; text: string }>();
  inserted = new SvelteSet<string>();
  question = $state("");
  livePanel = $state.raw<LivePanel>();
  panelOpen = $state(true);
  namedMention = $state.raw<Mention>();
  mention = $state.raw<Mention>();
  segments = $state.raw<Segment[]>([]);
  covered = $state(0);
  query = $state("");
  filter = $state<SpeakerFilter>("all");
  activeMatch = $state(0);
  footerNotice = $state<string>();
  seconds = $state(0);

  recording = $derived(this.state === "recording");
  tabs = $derived(
    visibleTabs({
      recording: this.recording,
      hasAnswers: this.panel.answers.length > 0 || this.thinking !== undefined,
      hasSummary: this.panel.hasSummary,
      withEvent: this.panel.timing !== undefined,
      transcript: desktop.showsTranscript,
    }),
  );
  shownTab = $derived(this.tabs.includes(this.tab) ? this.tab : "notes");
  hasPassiveLive = $derived(
    !panelIsEmpty(this.livePanel) || this.panel.liveCards.length > 0 || this.mention !== undefined,
  );

  private editor: Editor | undefined;
  private loaded = 0;
  private readingSegments = false;
  private forgetMention: ReturnType<typeof setTimeout> | undefined;

  follow(): () => void {
    const stops = [
      on("meeting", (data) => this.isOpen(data) && void this.refresh()),
      on("live", (data) => this.isOpen(data) && this.caughtUp(fields(data))),
      on("brief", (data) => this.isOpen(data) && (this.panel.briefError = text(fields(data)["error"]))),
      on("goals", (data) => this.isOpen(data) && (this.panel.goalsError = text(fields(data)["error"]))),
      on("clip", (data) => this.panel.clipChanged(text(fields(data)["key"]) ?? null)),
      on("screenshot", (data) => this.captured(fields(data))),
    ];
    return () => stops.forEach((stop) => stop());
  }

  private isOpen(data: unknown): boolean {
    return this.panel.folder !== undefined && fields(data)["folder"] === this.panel.folder;
  }

  attach(editor: Editor | undefined): void {
    this.editor = editor;
    if (editor) void this.loadNotes();
  }

  show(tab: Tab): void {
    this.tab = tab;
    this.footerNotice = undefined;
    if (tab === "notes") this.editor?.focus();
  }

  async receive(described: Record<string, unknown>): Promise<void> {
    this.title = text(described["title"]) ?? "";
    this.state = (text(described["state"]) ?? "loose") as NotebookState;
    this.readOnly = flag(described["read_only"]);
    this.panel.me = desktop.me;
    this.panel.briefLoading = flag(described["preparing_brief"]);
    const generation = number(described["generation"]) ?? 0;
    const folder = text(described["folder"]);
    if (!folder || (generation === this.generation && folder === this.panel.folder)) return;
    this.generation = generation;
    this.start = new Date(text(described["start"]) ?? Date.now());
    await this.open(folder);
  }

  private async open(folder: string): Promise<void> {
    this.forget();
    await Promise.all([this.loadNotes(), this.panel.load(folder)]);
    if (this.panel.folder !== folder) return;
    this.receiveMeeting();
    this.tab = initialTab(this.recording, this.panel.hasSummary);
    void this.refreshSegments();
  }

  private forget(): void {
    this.thinking = undefined;
    this.liveError = undefined;
    this.inserted.clear();
    this.question = "";
    this.livePanel = undefined;
    this.namedMention = undefined;
    this.mention = undefined;
    this.segments = [];
    this.covered = 0;
    this.query = "";
    this.filter = "all";
    this.activeMatch = 0;
    this.footerNotice = undefined;
  }

  private async loadNotes(): Promise<void> {
    if (!this.editor || !this.generation) return;
    const read = fields(await call("notes.read"));
    if (number(read["generation"]) !== this.generation) return;
    this.loaded = this.generation;
    this.editor.load(text(read["text"]) ?? "", list(read["times"]) as number[]);
  }

  private async refresh(): Promise<void> {
    const folder = this.panel.folder;
    if (folder && (await this.panel.load(folder))) this.receiveMeeting();
  }

  receiveMeeting(): void {
    this.livePanel = nextPanel(this.livePanel, readPanel(this.panel.livePanelFile));
  }

  heartbeat(now: Date, seconds: number): void {
    this.seconds = seconds;
    this.panel.heartbeat(now, this.recording);
  }

  async changed(content: string): Promise<number[] | undefined> {
    const written = await call("notes.write", { generation: this.loaded, text: content });
    const times = fields(written)["times"];
    return Array.isArray(times) ? (times as number[]) : undefined;
  }

  async saveScreenshot(png: string): Promise<string | undefined> {
    try {
      return text(fields(await call("notes.screenshot", { png }))["path"]);
    } catch (problem) {
      this.footerNotice = reason(problem);
      return undefined;
    }
  }

  capture(): void {
    call("notes.capture").catch((problem: unknown) => (this.footerNotice = reason(problem)));
  }

  private captured(data: Record<string, unknown>): void {
    const path = text(data["path"]);
    if (path) {
      this.show("notes");
      this.editor?.insertPicture(path);
    } else {
      this.footerNotice = text(data["error"]);
    }
  }

  insertAnswer(answer: LiveAnswer): void {
    this.insert(answerKey(answer), quoteAnswer(answer));
  }

  insertItem(item: PanelItem, group: PanelGroup): void {
    this.insert(itemKey(item, group), quoteItem(item, group));
  }

  private insert(key: string, quote: string): void {
    if (!this.editor || this.readOnly || this.inserted.has(key)) return;
    this.editor.append(insertion(quote, this.editor.content()));
    this.inserted.add(key);
  }

  async ask(mode: LiveMode, question?: string): Promise<void> {
    const folder = this.panel.folder;
    if (!this.recording || this.thinking || !folder) return;
    this.thinking = { mode, question };
    this.liveError = undefined;
    const shown = (why: string) => ({
      title: question ? t("“%@”", question) : modeTitle(mode),
      text: t("I could not answer: %@", why),
    });
    let failed: string | undefined;
    let answer: LiveAnswer | undefined;
    try {
      answer = readAnswer(await call("meeting.live", { folder, mode, question }));
    } catch (problem) {
      failed = reason(problem);
    }
    if (this.panel.folder !== folder) return;
    this.thinking = undefined;
    if (failed !== undefined) this.liveError = shown(failed);
    if (answer) this.panel.addAnswer(answer);
  }

  private caughtUp(data: Record<string, unknown>): void {
    const mention = latestMention(readMentions(data["mentions"]));
    if (mention) this.named(mention);
    void this.refreshSegments();
  }

  private named(mention: Mention): void {
    this.namedMention = mention;
    clearTimeout(this.forgetMention);
    this.forgetMention = setTimeout(() => (this.namedMention = undefined), NAMING_DURATION_MS);
  }

  showMention(mention: Mention): void {
    this.mention = mention;
    this.show("live");
  }

  async refreshSegments(): Promise<void> {
    const folder = this.panel.folder;
    if (!this.recording || !desktop.showsTranscript || this.readingSegments || !folder) return;
    this.readingSegments = true;
    try {
      const since = nextSince(this.covered);
      const read = fields(await call("meeting.segments", { folder, since }));
      if (this.panel.folder !== folder) return;
      this.segments = merge(this.segments, readSegments(read["segments"]));
      this.covered = number(read["covered_until"]) ?? this.covered;
    } catch (problem) {
      console.error("meeting.segments", problem);
    } finally {
      this.readingSegments = false;
    }
  }

  toggleSharing(): void {
    tell("preferences.set", { hidden_when_sharing: !desktop.hiddenWhenSharing });
  }
}

export const notebook = new Notebook();
