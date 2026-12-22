import { t } from "./l10n";
import { type Fields, fields, flag, number, rows, text, texts } from "./read";

export type Role = "summary" | "after" | "email" | "live" | "brief";
export const ROLES: Role[] = ["summary", "after", "email", "live", "brief"];
export type Endpoint = { url: string; hasKey: boolean; needsKey: boolean };
export type Model = {
  provider: string;
  chosen: Record<string, string>;
  effective: Record<string, string>;
  anthropic: Endpoint;
  compatible: Endpoint;
  claude: { found: boolean; path?: string | undefined };
};
export type Settings = {
  me: string;
  language: string;
  engine: string;
  engines: string[];
  voices: boolean;
  summary: boolean;
  structured: boolean;
  emailStyle: string;
  email: string;
  model: Model;
};
export type Preset = {
  id: string;
  provider: string;
  url?: string;
  place: "subscription" | "cloud" | "local";
};
export type Totals = {
  calls: number;
  tokens?: number | undefined;
  cost?: number | undefined;
};
export type Usage = { total: Totals; roles: { role: string; totals: Totals }[] };
export type Trial = { works: boolean; detail: string; seconds: number };
export type Models = {
  names: string[];
  suggested?: string | undefined;
  error?: string | undefined;
};

const COMPATIBLE = "openai-compatible";
const CLAUDE: Preset = { id: "claude-code", provider: "claude-code", place: "subscription" };
const ANTHROPIC: Preset = {
  id: "anthropic",
  provider: "anthropic",
  url: "https://api.anthropic.com",
  place: "cloud",
};
const OTHER: Preset = { id: "custom", provider: COMPATIBLE, place: "cloud" };
export const PRESETS: Preset[] = [
  CLAUDE,
  ANTHROPIC,
  { id: "openai", provider: COMPATIBLE, url: "https://api.openai.com/v1", place: "cloud" },
  { id: "openrouter", provider: COMPATIBLE, url: "https://openrouter.ai/api/v1", place: "cloud" },
  { id: "ollama", provider: COMPATIBLE, url: "http://localhost:11434/v1", place: "local" },
  { id: "lmstudio", provider: COMPATIBLE, url: "http://localhost:1234/v1", place: "local" },
  OTHER,
];

function strings(value: unknown): Record<string, string> {
  const pairs = Object.entries(fields(value)).flatMap(([key, name]) => {
    const said = text(name);
    return said ? [[key, said] as const] : [];
  });
  return Object.fromEntries(pairs);
}

function endpoint(value: unknown, needsKey: boolean): Endpoint {
  const row = fields(value);
  const required = row["key_required"];
  return {
    url: text(row["base_url"]) ?? "",
    hasKey: flag(row["key_set"]),
    needsKey: typeof required === "boolean" ? required : needsKey,
  };
}

function readModel(value: unknown): Model {
  const model = fields(value);
  const claude = fields(model["claude_code"]);
  return {
    provider: text(model["provider"]) ?? "",
    chosen: strings(model["models"]),
    effective: strings(model["effective"]),
    anthropic: endpoint(model["anthropic"], true),
    compatible: endpoint(model["openai_compatible"], false),
    claude: { found: flag(claude["found"]), path: text(claude["path"]) },
  };
}

export function readSettings(answer: unknown): Settings | undefined {
  const row = fields(fields(answer)["settings"]);
  if (text(fields(row["llm"])["provider"]) === undefined) return undefined;
  return {
    me: text(row["me"]) ?? "",
    language: text(row["language"]) ?? "en",
    engine: text(row["engine"]) ?? "",
    engines: texts(row["engines"]),
    voices: row["voices_enabled"] !== false,
    summary: row["summary_enabled"] !== false,
    structured: row["summary_structured"] !== false,
    emailStyle: text(row["email_style"]) ?? "",
    email: text(row["my_email"]) ?? "",
    model: readModel(row["llm"]),
  };
}

export function presetOf(model: Model): Preset {
  if (model.provider === CLAUDE.provider) return CLAUDE;
  if (model.provider === ANTHROPIC.provider) return ANTHROPIC;
  const url = model.compatible.url.replace(/^\/+|\/+$/g, "");
  return PRESETS.find((preset) => preset.provider === COMPATIBLE && preset.url === url) ?? OTHER;
}

function readTotals(value: unknown): Totals {
  const row = fields(value);
  const [input, output] = [number(row["input_tokens"]), number(row["output_tokens"])];
  return {
    calls: number(row["calls"]) ?? 0,
    tokens: input === undefined || output === undefined ? undefined : input + output,
    cost: number(row["cost_usd"]),
  };
}

export function readUsage(value: unknown): Usage {
  const report = fields(value);
  const roles = Object.entries(fields(report["by_role"])).map(([role, totals]) => ({
    role,
    totals: readTotals(totals),
  }));
  return {
    total: readTotals(report["total"] ?? { calls: report["calls"] }),
    roles: roles.sort((first, second) => second.totals.calls - first.totals.calls),
  };
}

export function readTrial(value: unknown): Trial {
  const trial = fields(value);
  return {
    works: flag(trial["working"]),
    detail: text(trial["detail"]) ?? "",
    seconds: number(trial["seconds"]) ?? 0,
  };
}

export function readModels(value: unknown): Models {
  const list = fields(value);
  return { names: texts(list["models"]), suggested: text(list["suggested"]), error: text(list["error"]) };
}

export function needsModel(model: Model): boolean {
  return !model.effective["summary"];
}

export function firstModel(model: Model, offered: Models): string | undefined {
  return needsModel(model) && presetOf(model).place === "local" ? offered.suggested : undefined;
}

export type Calendar = {
  id: string;
  name: string;
  kind: string;
  address: string;
  problem?: string | undefined;
};

export function readCalendars(value: unknown): Calendar[] {
  return rows(value).map((row: Fields) => ({
    id: text(row["id"]) ?? "",
    name: text(row["name"]) ?? "",
    kind: text(row["kind"]) ?? "",
    address: text(row["address"]) ?? "",
    problem: text(row["problem"]),
  }));
}

export function presetName(preset: Preset): string {
  const names: Record<string, string> = {
    "claude-code": t("Claude Code"),
    anthropic: t("Anthropic API"),
    openai: t("OpenAI API"),
    openrouter: t("OpenRouter"),
    ollama: t("Ollama"),
    lmstudio: t("LM Studio"),
  };
  return names[preset.id] ?? t("Other compatible server");
}

export function presetDetail(preset: Preset): string {
  const details: Record<string, string> = {
    "claude-code": t("Your Claude subscription, through the claude command. No key is stored."),
    anthropic: t("Pay per use with your Anthropic key. Prompt caching lowers follow-ups."),
    openai: t("Pay per use with your OpenAI key."),
    openrouter: t("One key for many providers and models."),
    ollama: t("Free and private: models running on this computer."),
    lmstudio: t("Free and private: the model loaded in LM Studio."),
  };
  return details[preset.id] ?? t("Any server that speaks the OpenAI chat format.");
}

export function presetPlace(preset: Preset): string {
  return {
    subscription: t("Your subscription"),
    cloud: t("Cloud · pay per use"),
    local: t("On this computer · free"),
  }[preset.place];
}

export function roleTitle(role: string): string {
  const titles: Record<string, string> = {
    summary: t("Summary"),
    after: t("Sections and tasks"),
    email: t("Follow-up email"),
    live: t("Live panel and Ask Tácito"),
    brief: t("Brief before a meeting"),
    ask: t("Ask Tácito"),
  };
  return titles[role] ?? role;
}

export function roleDetail(role: Role): string {
  return {
    summary: t("Once per meeting, with the whole transcript"),
    after: t("Once per meeting, from the transcript and your notes"),
    email: t("Only when you ask for a draft"),
    live: t("Only when you ask, during or after a meeting"),
    brief: t("Before a calendar meeting, from earlier ones"),
  }[role];
}

export function engineName(engine: string): string {
  const names: Record<string, string> = {
    whisper_cpp: "whisper.cpp",
    mlx_whisper: "MLX Whisper",
    parakeet: "Parakeet",
    elevenlabs: "ElevenLabs Scribe",
  };
  return names[engine] ?? engine;
}

export function engineDetail(engine: string): string {
  const details: Record<string, string> = {
    whisper_cpp: t("Local. Recommended: accurate and uses your Dictionary"),
    elevenlabs: t("Cloud: the audio is sent to ElevenLabs and needs an API key"),
  };
  return details[engine] ?? "";
}
