import { fixture, t } from "../lib/l10n";
import type { Fields } from "../lib/read";
import { workspace } from "../main/workspace.svelte";
import { people } from "../people/people.svelte";
import { plugins } from "../plugins/plugins.svelte";
import { type Page, settings } from "../settings/settings.svelte";
import { attended, invitedPeople, meetings, profile, upcoming, workMeeting } from "./meetings";
import { catalog, connections, installed, settingsFile, usage } from "./preferences";
import { NOW } from "./samples";
import type { Scene } from "./scene";

type Main = {
  name: string;
  opened?: Fields;
  assistant?: boolean;
  state?: Fields;
  answers?: Record<string, unknown>;
  adjust?: () => void;
  ready?: () => boolean;
};

const CHECKS = [
  { id: "pipeline", state: "allowed" },
  { id: "audio", state: "allowed" },
  { id: "calendar", state: "denied" },
];
const connected = () => ({ "settings.connections": connections() });
const invited = () => ({
  state: { upcoming: invitedPeople(NOW) },
  answers: { "meetings.list": attended() },
});
const FIRST = "/missing/meeting/a";

function main({ name, opened, assistant, state, answers, adjust, ready }: Main): Scene {
  return {
    name,
    window: "main",
    width: 1440,
    height: 900,
    state: {
      me: "Sam Taylor",
      phase: "listening",
      can_record: true,
      python: "/home/you/.local/share/tacito/runtime/pipeline/.venv/bin/python",
      meetings_folder: "/home/you/Documents/Tacito",
      plugins_folder: "~/.config/tacito/plugins",
      shortcut: "Ctrl+Alt+N",
      pipeline_ready: true,
      login_item: true,
      uses_calendar: true,
      calendars: [
        {
          id: "work",
          name: fixture("Acme product committee"),
          kind: "link",
          address: "https://calendar.example/work.ics",
        },
      ],
      upcoming: upcoming(),
      preferences: { assistant_open: assistant ?? false, background_transcription: true, open_notes: true },
      ...state,
    },
    answers: {
      "recent.get": meetings(),
      "meetings.list": meetings(),
      "settings.get": settingsFile(),
      "settings.usage": usage(),
      "settings.connections": { clients: [] },
      "plugins.list": { sdk: true, plugins: installed() },
      "plugins.catalog": { plugins: catalog() },
      "voices.known": { "Alice Martin": 6, "Dan Novak": 2 },
      "glossary.list": {
        terms: ["Globex", "ACME-12", "Kubernetes", "Sam Taylor", "OKR", "pgvector"],
        base: ["Tácito", "MCP"],
      },
      "meeting.read": workMeeting(),
      "meetings.person": profile(),
      ...answers,
    },
    opened: opened ?? {},
    ready: ready ?? (() => workspace.recent.length > 0),
    adjust: adjust ?? (() => undefined),
  };
}

function meeting(name: string, tab: "summary" | "transcript" | "notes", chat = false): Scene {
  return main({
    name,
    assistant: true,
    opened: { meeting: FIRST },
    ready: () => workspace.panel.folder === FIRST && workspace.panel.hasSummary,
    adjust: () => {
      workspace.tab = tab;
      if (chat) workspace.chat.messages = conversation();
    },
  });
}

function conversation(): typeof workspace.chat.messages {
  return [
    { id: 1, role: "user", text: fixture("What did I promise to do?"), sources: [] },
    {
      id: 2,
      role: "assistant",
      text: fixture("- Send Alice the final feature list"),
      sources: [{ folder: FIRST, title: fixture("Acme product committee"), date: "2026-12-02 10:00" }],
    },
  ];
}

function page(name: string, page: Page, plugin?: string): Scene {
  return main({
    name,
    opened: { section: "settings", page },
    state: { checks: CHECKS },
    ready: () => settings.values !== undefined && plugins.all.length > 0,
    adjust: () => {
      settings.trial = { works: true, detail: "OK", seconds: 2.4 };
      plugins.opened = plugin;
      plugins.reviewing = plugin;
    },
  });
}

function section(name: string, section: typeof workspace.section): Scene {
  return main({ name, adjust: () => workspace.go(section) });
}

async function openAlice(): Promise<void> {
  workspace.go("people");
  await people.refresh();
  const alice = people.all.find((person) => person.name === "Alice Martin");
  if (alice) await people.open(alice);
}

function question(): Scene {
  const committee = fixture("Acme product committee");
  return {
    name: "prompt-event-choice",
    window: "prompt",
    width: 360,
    height: 180,
    state: {
      phase: "asking",
      question: {
        line: `Teams · ${committee}`,
        detail: `16:00–16:30${t(" · %lld participants", 6)}`,
        choices: [
          `16:00–16:30 · ${committee}`,
          `16:00–17:00 · ${fixture("Rollout review with Northwind")}`,
          t("Another call (no calendar event)"),
        ],
        chosen: 0,
      },
      preferences: { open_notes: true, with_screen: false },
    },
    answers: {},
    opened: { kind: "question" },
  };
}

function notice(): Scene {
  return {
    name: "prompt-notice",
    window: "notice",
    width: 360,
    height: 100,
    state: {},
    answers: {},
    opened: {
      kind: "notice",
      id: "notice-1",
      title: fixture("Acme product committee"),
      body: t("Saved. The transcript now has the names."),
      opens: true,
    },
  };
}

function finished(): Scene {
  const names = ["Acme", "Northwind"];
  return {
    name: "prompt-finished-send",
    window: "notice",
    width: 360,
    height: 172,
    state: {},
    answers: {},
    opened: {
      kind: "finished",
      id: "finished:/missing/meeting/a",
      folder: FIRST,
      title: t("Recording finished: %@", fixture("Acme product committee")),
      body: t("%lld min · %@. Transcribing in the background…", 32, t("stopped by hand")),
      actions: [{ id: "0:sharepoint", label: t("Send to %@", "SharePoint") }],
      project: { decision: { project: "Acme", source: "auto" }, names, reason: "series" },
    },
  };
}

function voices(): Scene {
  return {
    name: "voices",
    window: "voices",
    width: 480,
    height: 360,
    state: {},
    answers: { "meeting.read": workMeeting() },
    opened: { folder: FIRST },
  };
}

export function windows(): Scene[] {
  return [
    section("16-main-meetings", "meetings"),
    main({ name: "17-main-people", ...invited(), adjust: () => workspace.go("people") }),
    main({
      name: "18-main-profile",
      ...invited(),
      adjust: () => void openAlice(),
    }),
    page("19-main-settings", "general"),
    page("19b-settings-recording", "recording"),
    page("19c-settings-transcription", "transcription"),
    page("19d-settings-permissions", "permissions"),
    page("24-settings-plugin-approval", "plugins", "issue-keys"),
    main({
      name: "25-settings-connect-ai",
      answers: connected(),
      ready: () => workspace.connections.clients.length > 0,
      adjust: () => {
        workspace.go("connect");
        setTimeout(() => document.querySelector<HTMLElement>(".center button")?.click());
      },
    }),
    main({ name: "26-main-home", assistant: true }),
    meeting("27-meeting-overview", "summary", true),
    meeting("28-meeting-transcript", "transcript"),
    meeting("29-meeting-notes", "notes"),
    section("30-main-dictionary", "dictionary"),
    page("31-settings-ai", "ai"),
    page("32-settings-plugins", "plugins"),
    main({
      name: "33-connect-ai",
      answers: connected(),
      ready: () => workspace.connections.clients.length > 0,
      adjust: () => workspace.go("connect"),
    }),
    question(),
    notice(),
    finished(),
    voices(),
  ];
}
