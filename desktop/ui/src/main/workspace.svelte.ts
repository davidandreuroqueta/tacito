import { untrack } from "svelte";
import { Chat } from "../assistant/chat.svelte";
import { call, on, reason, tell } from "../lib/bridge";
import { type Client, clients } from "../lib/clients";
import { type Connections, readConnections } from "../lib/connections";
import { desktop } from "../lib/desktop.svelte";
import { t } from "../lib/l10n";
import { type Meeting, header, readMeetings } from "../lib/meetings";
import { fields, flag, text } from "../lib/read";
import { turns } from "../lib/transcript";
import { type VoicesFile, readVoices } from "../lib/voices";
import { MeetingPanel } from "../meeting/panel.svelte";
import { plugins } from "../plugins/plugins.svelte";
import { type Page, settings } from "../settings/settings.svelte";

export type Section = "home" | "meetings" | "people" | "dictionary" | "settings" | "connect";
export type Tab = "notes" | "summary" | "transcript";

export class Workspace {
  chat = new Chat();
  panel = new MeetingPanel();
  section = $state<Section>("home");
  opened = $state<string>();
  name = $state("");
  voices = $state.raw<VoicesFile>();
  tab = $state<Tab>("summary");
  transcriptQuery = $state("");
  recent = $state.raw<Meeting[]>([]);
  assistantOpen = $state(true);
  query = $state("");
  searched = $state("");
  results = $state.raw<Meeting[]>();
  searching = $state(false);
  searchError = $state("");
  connections = $state.raw<Connections>({ clients: [], others: [] });

  clients = $derived<Client[]>(clients(text(desktop.raw["python"]) ?? "", desktop.windows));
  header = $derived(header(this.panel.meta, this.name));
  turns = $derived(turns(this.panel.lines));
  scope = $derived(this.section === "meetings" ? this.opened : undefined);

  follow(): () => void {
    this.assistantOpen = flag(desktop.preferences["assistant_open"]);
    this.panel.me = desktop.me;
    const stops = [
      on("recent", (recent) => (this.recent = readMeetings(recent))),
      on("meeting", (data) => void this.changed(text(fields(data)["folder"]))),
      on("clip", (data) => this.panel.clipChanged(text(fields(data)["key"]) ?? null)),
      on("plugins", () => void this.readPlugins()),
    ];
    void call("recent.get").then((recent) => (this.recent = readMeetings(recent)));
    void this.readPlugins();
    void this.refreshConnections();
    return () => stops.forEach((stop) => stop());
  }

  arrive(opened: Record<string, unknown>): void {
    untrack(() => {
      const meeting = text(opened["meeting"]);
      if (meeting) void this.open(meeting);
      if (opened["section"] === "settings") this.openSettings((text(opened["page"]) ?? "general") as Page);
    });
  }

  go(section: Section): void {
    if (section !== this.section || section === "meetings") this.close();
    this.section = section;
  }

  openSettings(page: Page): void {
    this.go("settings");
    settings.show(page);
  }

  async open(folder: string): Promise<void> {
    const fresh = folder !== this.opened;
    this.section = "meetings";
    this.opened = folder;
    this.panel.me = desktop.me;
    const read = await this.read(folder);
    if (read && fresh) {
      this.transcriptQuery = "";
      this.tab = this.usefulTab();
    }
  }

  private async read(folder: string): Promise<boolean> {
    if (folder !== this.panel.folder) this.forget();
    const read = await this.panel.load(folder);
    if (!read) return false;
    this.name = text(read["name"]) ?? "";
    this.voices = readVoices(read["voices"]);
    return true;
  }

  private forget(): void {
    this.panel.receive({});
    this.name = "";
    this.voices = undefined;
  }

  private usefulTab(): Tab {
    if (this.panel.hasSummary) return "summary";
    return !this.panel.notes && this.turns.length > 0 ? "transcript" : "notes";
  }

  private async changed(folder: string | undefined): Promise<void> {
    if (folder !== undefined && folder === this.opened) await this.read(folder);
  }

  close(): void {
    if (this.opened === undefined) return;
    if (this.panel.playing) this.panel.stop();
    this.opened = undefined;
  }

  toggleAssistant(open = !this.assistantOpen): void {
    this.assistantOpen = open;
    tell("preferences.set", { assistant_open: open });
  }

  async search(): Promise<void> {
    const query = this.query.trim();
    this.searched = query;
    this.searchError = "";
    this.go("meetings");
    if (!query) {
      this.results = undefined;
      this.searching = false;
      return;
    }
    this.searching = true;
    try {
      const found = readMeetings(await call("meetings.search", { query }));
      if (this.searched === query) this.results = found;
    } catch (problem) {
      if (this.searched !== query) return;
      this.results = [];
      this.searchError = t("The search failed: %@", reason(problem));
    }
    this.searching = false;
  }

  clearSearch(): void {
    this.query = "";
    this.searched = "";
    this.results = undefined;
    this.searchError = "";
    this.searching = false;
  }

  async readPlugins(): Promise<void> {
    this.panel.receivePlugins(await plugins.refresh());
  }

  async refreshConnections(): Promise<void> {
    const read = await call("settings.connections").catch(() => undefined);
    if (read !== undefined) this.connections = readConnections(read);
  }
}

export const workspace = new Workspace();
