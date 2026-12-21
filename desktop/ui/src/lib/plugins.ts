import { t } from "./l10n";
import { type Fields, flag, isFields, rows, text, texts } from "./read";

export type Display = {
  name: string;
  summary: string;
  category?: string | undefined;
  author?: string | undefined;
  homepage?: string | undefined;
  symbol?: string | undefined;
  tint?: string | undefined;
  readme?: string | undefined;
  bundled: boolean;
  folder?: string | undefined;
};
export type Status = "enabled" | "disabled" | "needs_approval";
export type ConfigField = {
  key: string;
  title: string;
  description: string;
  sensitive: boolean;
  set: boolean;
  value: string;
};
export type ApprovalLine = { title: string; detail: string; isCode: boolean };
export type Installed = {
  status: Status;
  hash: string;
  fields: ConfigField[];
  approval: ApprovalLine[];
  lastError?: { event: string; error: string } | undefined;
};
export type Plugin = {
  name: string;
  version: string;
  description: string;
  display: Display;
  scopes: string[];
  events: string[];
  installed?: Installed | undefined;
};

function trimmed(value: unknown): string | undefined {
  return text(value)?.trim() || undefined;
}

function tint(value: unknown): string | undefined {
  const color = trimmed(value);
  return color && /^#[0-9a-fA-F]{6}$/.test(color) ? color : undefined;
}

function readDisplay(row: Fields, bundled: boolean): Display {
  return {
    name: trimmed(row["display_name"]) ?? text(row["name"]) ?? "",
    summary: trimmed(row["summary"]) ?? text(row["description"]) ?? "",
    category: trimmed(row["category"]),
    author: trimmed(row["author"]),
    homepage: trimmed(row["homepage"]),
    symbol: trimmed(row["symbol"]),
    tint: tint(row["tint"]),
    readme: trimmed(row["readme"]),
    bundled,
    folder: trimmed(row["dir"]),
  };
}

function shown(value: unknown): string {
  return typeof value === "string" || typeof value === "number" || typeof value === "boolean"
    ? String(value)
    : "";
}

function readField(row: Fields): ConfigField {
  const key = text(row["key"]) ?? "";
  return {
    key,
    title: text(row["title"]) ?? key,
    description: text(row["description"]) ?? "",
    sensitive: flag(row["sensitive"]),
    set: flag(row["set"]),
    value: shown(row["value"]),
  };
}

function events(row: Fields): string[] {
  return [...new Set(rows(row["hooks"]).flatMap((hook) => text(hook["event"]) ?? []))];
}

function together(title: string, items: string[], isCode: boolean): ApprovalLine[] {
  const detail = [...new Set(items)].join(isCode ? ", " : "\n");
  return detail ? [{ title, detail, isCode }] : [];
}

function each(title: string, items: string[]): ApprovalLine[] {
  return items.map((detail) => ({ title, detail, isCode: true }));
}

function approval(row: Fields): ApprovalLine[] {
  const servers = rows(row["servers"]);
  const hooks = rows(row["hooks"]);
  const commands = [
    ...servers.filter((server) => server["kind"] === "stdio"),
    ...hooks.filter((hook) => hook["kind"] === "command"),
  ].flatMap((source) => text(source["command"]) ?? []);
  const calls = hooks.flatMap((hook) => {
    const tool = text(hook["tool"]);
    return tool ? [[tool, text(hook["input"])].filter(Boolean).join("\n")] : [];
  });
  return [
    ...each(t("Runs"), commands),
    ...each(
      t("Connects to"),
      servers.flatMap((server) => text(server["url"]) ?? []),
    ),
    ...together(
      t("Gets these environment variables"),
      [...servers, ...hooks].flatMap((source) => texts(source["env"])),
      true,
    ),
    ...together(
      t("Sends these headers"),
      servers.flatMap((server) => texts(server["headers"])),
      true,
    ),
    ...each(t("Calls"), calls),
    ...each(
      t("When someone says"),
      hooks.flatMap((hook) => text(hook["match"]) ?? []),
    ),
    ...together(t("Receives"), texts(row["scopes"]).map(scopeText), false),
    ...together(t("When"), events(row).map(eventText), false),
  ];
}

function readInstalled(row: Fields): Installed {
  const status = text(row["status"]);
  const problem = isFields(row["last_error"]) ? row["last_error"] : undefined;
  return {
    status: status === "enabled" || status === "needs_approval" ? status : "disabled",
    hash: text(row["hash"]) ?? "",
    fields: rows(row["user_config"]).map(readField),
    approval: approval(row),
    lastError: problem && { event: text(problem["event"]) ?? "", error: text(problem["error"]) ?? "" },
  };
}

function readPlugin(row: Fields, catalog: boolean): Plugin {
  return {
    name: text(row["name"]) ?? "",
    version: text(row["version"]) ?? "",
    description: text(row["description"]) ?? "",
    display: readDisplay(row, catalog || row["source"] === "bundled"),
    scopes: texts(row["scopes"]),
    events: catalog ? texts(row["events"]) : events(row),
    installed: catalog ? undefined : readInstalled(row),
  };
}

function completed(plugin: Plugin, bundled: Plugin | undefined): Plugin {
  if (!bundled) return plugin;
  const [own, from] = [plugin.display, bundled.display];
  return {
    ...plugin,
    display: {
      ...own,
      bundled: true,
      name: own.name === plugin.name ? from.name : own.name,
      summary: own.summary === plugin.description ? from.summary : own.summary,
      category: own.category ?? from.category,
      author: own.author ?? from.author,
      readme: own.readme ?? from.readme,
      symbol: own.symbol ?? from.symbol,
      tint: own.symbol ? own.tint : from.tint,
    },
  };
}

export function readPlugins(listed: unknown, catalog: unknown): Plugin[] {
  const offered = rows(catalog).map((row) => readPlugin(row, true));
  const installed = rows(listed).map((row) => readPlugin(row, false));
  const known = new Set(installed.map((plugin) => plugin.name));
  return [
    ...installed.map((plugin) =>
      completed(
        plugin,
        offered.find((other) => other.name === plugin.name),
      ),
    ),
    ...offered.filter((plugin) => !known.has(plugin.name)),
  ];
}

export function readmeBody(readme: string | undefined): string | undefined {
  const lines = (readme ?? "").replaceAll("\r\n", "\n").split("\n");
  if (lines[0]?.startsWith("# ")) lines.shift();
  let fenced = false;
  const kept = lines.flatMap((line) => {
    if (line.trim().startsWith("```")) {
      fenced = !fenced;
      return [];
    }
    return [fenced ? `    ${line}` : line];
  });
  return kept.join("\n").trim() || undefined;
}

export function scopeText(scope: string): string {
  const texts: Record<string, string> = {
    "meeting.meta": t("Title, date and participants of the meeting"),
    summary: t("The meeting summary"),
    tasks: t("The tasks of the meeting"),
    notes: t("Your notes"),
    transcript: t("The full transcript"),
    segments: t("What is being said, while you record"),
  };
  return texts[scope] ?? scope;
}

export function eventText(event: string): string {
  const texts: Record<string, string> = {
    "meeting.processed": t("When a meeting has been processed"),
    "meeting.send": t("When you send a meeting"),
    "task.send": t("When you send tasks from the Overview tab"),
    "live.segments": t("Every few seconds while you record"),
    "brief.daily": t("With the daily brief"),
  };
  return texts[event] ?? event;
}

export function statusText(plugin: Plugin): string {
  const installed = plugin.installed;
  if (!installed) return t("Not installed");
  if (installed.lastError && installed.status === "enabled") return t("Active, with an error");
  return {
    enabled: t("Active"),
    disabled: t("Installed, off"),
    needs_approval: t("Changed: approve again"),
  }[installed.status];
}

export function version(plugin: Plugin): string | undefined {
  return plugin.version ? `v${plugin.version}` : undefined;
}

export function statusColor(plugin: Plugin): string {
  const installed = plugin.installed;
  if (!installed) return "color-mix(in srgb, var(--secondary) 40%, transparent)";
  if (installed.lastError && installed.status === "enabled") return "var(--orange)";
  return {
    enabled: "var(--green-dot)",
    disabled: "color-mix(in srgb, var(--secondary) 60%, transparent)",
    needs_approval: "var(--pink)",
  }[installed.status];
}
