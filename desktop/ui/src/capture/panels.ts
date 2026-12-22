import { taskKey } from "../lib/actions";
import { t } from "../lib/l10n";
import { answerKey, itemKey, modeTitle } from "../lib/live";
import type { Tab } from "../lib/notes";
import { readProject } from "../lib/projects";
import type { Fields } from "../lib/read";
import { type Notebook, notebook } from "../notes/notebook.svelte";
import { FOLDER, NOW, RECORDED, event, samples, segments, times } from "./samples";
import type { Scene } from "./scene";

type Panel = {
  name: string;
  tab: Tab;
  height?: number;
  state?: "recording" | "finished" | "loose";
  notes?: string;
  event?: [number, number];
  preparing?: boolean;
  transcript?: boolean;
  read?: Fields;
  plugins?: Fields[];
  adjust?: (notebook: Notebook) => void;
};

const AFTER = { state: "finished", tab: "after", event: [60, -2] } as const;

function sender(name: string, event: string, label: string): Fields {
  return { name, status: "enabled", hooks: [{ event, index: 0, label }] };
}

function state(panel: Panel, title: string): Fields {
  const state = panel.state ?? "recording";
  const recording = state === "recording";
  return {
    me: "Sam Taylor",
    phase: recording ? "recording" : "listening",
    shortcut: "Ctrl+Alt+N",
    recording: recording ? { folder: FOLDER, title, seconds: RECORDED } : null,
    preferences: { show_live_transcript: panel.transcript ?? false, hidden_when_sharing: true },
    notebook: {
      folder: FOLDER,
      title,
      state,
      generation: 1,
      start: new Date(NOW.getTime() - RECORDED * 1000).toISOString(),
      preparing_brief: panel.preparing ?? false,
    },
  };
}

function scene(panel: Panel): Scene {
  const notes = panel.notes ?? samples.notes();
  const title = panel.state === "loose" ? samples.looseTitle() : samples.title();
  const meta = { title, ...(panel.event ? { event: event(...panel.event) } : {}) };
  return {
    name: panel.name,
    window: "notes",
    width: 400,
    height: panel.height ?? 600,
    state: state(panel, title),
    answers: {
      "notes.read": { text: notes, times: times(notes), generation: 1 },
      "meeting.read": { folder: FOLDER, meta, has_transcript: true, ...panel.read },
      "meeting.segments": segments(),
      "plugins.list": { plugins: panel.plugins ?? [] },
    },
    ready: () => notebook.panel.folder !== undefined,
    adjust: () => {
      notebook.show(panel.tab);
      panel.adjust?.(notebook);
    },
  };
}

const both = () => ({ answers: [samples.minuteAnswer(), samples.summaryAnswer()] });
const minute = () => ({ answers: [samples.minuteAnswer()] });

function live(): Panel[] {
  return [
    {
      name: "1-recording-live",
      tab: "live",
      read: both(),
      adjust: (notebook) => {
        const last = notebook.panel.answers.at(-1);
        if (last) notebook.inserted.add(answerKey(last));
      },
    },
    {
      name: "2-recording-thinking",
      tab: "live",
      read: minute(),
      adjust: (notebook) => (notebook.thinking = { mode: "five" }),
    },
    {
      name: "3-recording-error",
      tab: "live",
      read: minute(),
      adjust: (notebook) => {
        const why = "The model failed: claude-code: the claude binary was not found";
        notebook.liveError = { title: modeTitle("summary"), text: t("I could not answer: %@", why) };
      },
    },
    { name: "7-recording-live-empty", tab: "live", notes: "" },
    {
      name: "21-live-panel",
      tab: "live",
      height: 820,
      read: { ...minute(), live_panel: samples.panel(), live_cards: samples.cards() },
      adjust: (notebook) => {
        const task = notebook.livePanel?.tasks[0];
        if (task) notebook.inserted.add(itemKey(task, "tasks"));
      },
    },
    {
      name: "22-you-were-mentioned",
      tab: "live",
      height: 640,
      read: { live_panel: samples.panel() },
      adjust: (notebook) => {
        const mention = { at: 2395, text: samples.mention(), reason: "name" };
        notebook.namedMention = mention;
        notebook.mention = mention;
        notebook.panelOpen = false;
      },
    },
    {
      name: "23-cards",
      tab: "live",
      read: { answers: [samples.summaryAnswer()], live_cards: samples.cards() },
    },
  ];
}

function written(): Panel[] {
  const brief = { brief: samples.brief() };
  return [
    { name: "4-recording-notes", tab: "notes", read: { answers: [samples.summaryAnswer()] } },
    { name: "6-loose-note", tab: "notes", state: "loose", notes: samples.looseNotes() },
    { name: "8-before-brief", tab: "before", event: [15, 45], read: brief, height: 780 },
    { name: "9-before-loading", tab: "before", event: [1, 59], notes: "", preparing: true },
    { name: "10-notice-two-thirds", tab: "before", event: [41, 19], read: brief, height: 700 },
    { name: "11-notice-in-notes", tab: "notes", event: [41, 19], read: brief },
    { name: "34-short-notes-with-brief", tab: "notes", event: [41, 19], read: brief, height: 260 },
    {
      name: "20-transcript",
      tab: "transcript",
      event: [41, 19],
      read: brief,
      transcript: true,
      adjust: (notebook) => {
        notebook.query = samples.query();
        notebook.activeMatch = 1;
      },
    },
  ];
}

function after(): Panel[] {
  const summary = { summary: samples.summary() };
  return [
    {
      name: "5-finished-after",
      state: "finished",
      tab: "after",
      read: { answers: [samples.summaryAnswer()], summary_markdown: samples.summaryMarkdown() },
    },
    {
      ...AFTER,
      name: "12-after-summary",
      event: [60, -2],
      read: summary,
      height: 760,
      adjust: (notebook) => (notebook.panel.playing = samples.playing()),
    },
    {
      ...AFTER,
      name: "13-after-tasks",
      event: [60, -2],
      read: { ...summary, live_cards: samples.processedCards() },
      height: 640,
      plugins: [sender("linear", "task.send", "Linear")],
      adjust: (notebook) => {
        notebook.panel.jump = "tasks";
        notebook.panel.busy = [`${taskKey({ plugin: "linear", hook: 0, label: "Linear" })}-3`];
      },
    },
    {
      ...AFTER,
      name: "14-after-email",
      event: [60, -2],
      read: { ...summary, email: samples.email() },
      height: 760,
      adjust: (notebook) => (notebook.panel.jump = "email"),
    },
    {
      ...AFTER,
      name: "15-after-no-email",
      event: [60, -2],
      read: summary,
      height: 640,
      adjust: (notebook) => (notebook.panel.jump = "email"),
    },
    {
      ...AFTER,
      name: "35-after-send",
      event: [60, -2],
      read: summary,
      height: 640,
      plugins: [
        sender("archive", "meeting.send", "Archive"),
        sender("crm", "meeting.send", "CRM"),
        sender("sharepoint", "meeting.send", "SharePoint"),
      ],
      adjust: (notebook) => {
        const decision = { project: "Acme", source: "suggested" };
        const project = { decision, names: ["Acme", "Northwind"], reason: "attendees" };
        notebook.panel.project?.receive(readProject(project));
        notebook.panel.sends = {
          sharepoint: { state: "sent", detail: "alice/2026-12/2026-12-02 1000 Acme quarterly review.md" },
          archive: { state: "error", error: "the folder of the library does not exist" },
        };
      },
    },
  ];
}

export function panels(): Scene[] {
  return [...live(), ...written(), ...after()].map(scene);
}
