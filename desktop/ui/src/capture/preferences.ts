import { fixture } from "../lib/l10n";
import type { Fields } from "../lib/read";
import { NOW } from "./samples";

export function settingsFile(): Fields {
  return { settings: values() };
}

function values(): Fields {
  return {
    me: "Sam Taylor",
    language: "en",
    engine: "whisper_cpp",
    engines: ["whisper_cpp", "elevenlabs"],
    voices_enabled: true,
    summary_enabled: true,
    summary_structured: true,
    email_style: null,
    my_email: "sam.taylor@acme.example",
    llm: {
      provider: "claude-code",
      providers: ["claude-code", "anthropic", "openai-compatible"],
      models: { default: null, summary: null, after: null, email: null, live: null, brief: null },
      effective: { summary: "haiku", after: "haiku", email: "haiku", live: "haiku", brief: "haiku" },
      anthropic: { base_url: "https://api.anthropic.com", key_set: false },
      openai_compatible: { base_url: "http://localhost:11434/v1", key_set: false, key_required: false },
      claude_code: { found: true, path: "/home/you/.local/bin/claude" },
    },
  };
}

export function usage(): Fields {
  const used = (calls: number, input_tokens: number, output_tokens: number, cost_usd: number) => ({
    calls,
    input_tokens,
    output_tokens,
    cost_usd,
  });
  return {
    since: "2026-11-11T00:00:00",
    by_role: {
      summary: used(12, 410_000, 18_000, 0.52),
      live: used(26, 230_000, 9000, 0.27),
      email: used(4, 12_000, 2400, 0.02),
    },
    total: used(42, 652_000, 29_400, 0.81),
  };
}

export function connections(): Fields {
  const ago = (seconds: number) => new Date(NOW.getTime() - seconds * 1000).toISOString();
  const missing = (id: string) => ({ id, configured: false, connected: false });
  return {
    clients: [
      { id: "claude-code", configured: true, connected: true, last_seen: ago(240), sessions: 14, calls: 52 },
      { id: "claude-desktop", configured: true, connected: false },
      { id: "codex", configured: true, connected: true, last_seen: ago(90_000), sessions: 3, calls: 9 },
      ...["cursor", "vscode", "gemini"].map(missing),
      { id: "devin", configured: null, connected: false },
      missing("opencode"),
    ],
    unknown: [],
  };
}

const LINEAR = { name: "linear", version: "0.1.0", scopes: ["meeting.meta", "tasks"] };
const KEYS = { name: "issue-keys", version: "0.1.0", scopes: ["segments"] };
const FILE = { name: "brief-to-file", version: "0.1.0", scopes: ["summary"] };

export function installed(): Fields[] {
  const python = "/usr/bin/env python3 ${PLUGIN_ROOT}/hook.py";
  const hook = (event: string, kind: string, rest: Fields = {}) => [{ event, index: 0, kind, ...rest }];
  return [
    {
      ...LINEAR,
      description: fixture("Send meeting tasks to Linear"),
      status: "enabled",
      hash: "h1",
      servers: [
        { name: "linear", kind: "http", url: "https://mcp.linear.app/mcp", headers: ["Authorization"] },
      ],
      hooks: hook("task.send", "mcp_tool", {
        label: "Linear",
        tool: "save_issue",
        input: '{\n  "title": "{{task.text}}"\n}',
      }),
      user_config: [
        { key: "LINEAR_API_KEY", title: "Linear API key", sensitive: true, set: true },
        { key: "TEAM", title: fixture("Team name or key for new issues"), set: true, value: "ACME" },
      ],
    },
    {
      ...KEYS,
      description: fixture("Shows a card when someone mentions an issue key"),
      status: "disabled",
      hash: "h2",
      servers: [{ name: "keys", kind: "stdio", command: "uv run --script ${PLUGIN_ROOT}/server.py" }],
      hooks: hook("live.segments", "mcp_tool", {
        tool: "card_for_key",
        input: '{\n  "key": "{{match}}"\n}',
        match: String.raw`\b[A-Z][A-Z0-9]{1,9}-\d{1,6}\b`,
      }),
    },
    {
      ...FILE,
      description: fixture("Writes the daily brief to brief.txt"),
      status: "disabled",
      hash: "h3",
      servers: [],
      hooks: hook("brief.daily", "command", { command: python }),
    },
  ];
}

export function catalog(): Fields[] {
  const author = "Tácito";
  return [
    {
      name: "apple-notes",
      version: "0.1.0",
      description: fixture("Creates one Apple Notes note per meeting"),
      display_name: "Apple Notes",
      summary: fixture("One note per meeting, with the summary and the tasks"),
      category: "notes",
      author,
      symbol: "note.text",
      tint: "#F5B700",
      scopes: ["meeting.meta", "summary", "tasks", "notes"],
      events: ["meeting.processed"],
    },
    {
      ...LINEAR,
      description: fixture("Send meeting tasks to Linear"),
      display_name: "Linear",
      summary: fixture("Turns meeting tasks into Linear issues"),
      category: "tasks",
      author,
      symbol: "checklist",
      tint: "#5E6AD2",
      events: ["task.send"],
    },
    {
      ...KEYS,
      description: fixture("Shows a card when someone mentions an issue key"),
      display_name: "Issue keys",
      summary: fixture("A card when someone says an issue key"),
      category: "live",
      author,
      symbol: "number",
      tint: "#0A84FF",
      readme: `# Issue keys\n\n${fixture("Listens to what is said while you record")}`,
      events: ["live.segments"],
    },
  ];
}
