import { t } from "./l10n";

export type Client = { id: string; name: string; runs: boolean; location?: string; snippet: string };

const SERVER = "tacito";
const ARGUMENTS = ["-I", "-m", "tacito", "mcp"];
const PLAIN = /^[A-Za-z0-9\-_./=:@+%,]+$/;
const PLAIN_ON_WINDOWS = /^[A-Za-z0-9\-_./\\=:@+,]+$/;

function quoted(text: string, windows: boolean): string {
  if (windows) return PLAIN_ON_WINDOWS.test(text) ? text : `"${text.replaceAll('"', '\\"')}"`;
  return PLAIN.test(text) ? text : `'${text.replaceAll("'", String.raw`'\''`)}'`;
}

function indented(value: unknown): string {
  return JSON.stringify(value, null, 2);
}

export function clients(python: string, windows: boolean): Client[] {
  const line = [python, ...ARGUMENTS].map((word) => quoted(word, windows)).join(" ");
  const server = { args: ARGUMENTS, command: python };
  const typed = { args: ARGUMENTS, command: python, type: "stdio" };
  const servers = indented({ mcpServers: { [SERVER]: server } });
  const home = windows ? "%USERPROFILE%\\" : "~/";
  const path = (...parts: string[]) => home + parts.join(windows ? "\\" : "/");
  const desktop = windows
    ? "%APPDATA%\\Claude\\claude_desktop_config.json"
    : "~/.config/Claude/claude_desktop_config.json";
  const code = JSON.stringify({ args: ARGUMENTS, command: python, name: SERVER, type: "stdio" });
  const command = (id: string, name: string, snippet: string) => ({ id, name, runs: true, snippet });
  return [
    command("claude-code", "Claude Code", `claude mcp add --scope user ${SERVER} -- ${line}`),
    { id: "claude-desktop", name: "Claude Desktop", runs: false, location: desktop, snippet: servers },
    command("codex", "Codex", `codex mcp add ${SERVER} -- ${line}`),
    {
      id: "cursor",
      name: "Cursor",
      runs: false,
      location: path(".cursor", "mcp.json"),
      snippet: indented({ mcpServers: { [SERVER]: typed } }),
    },
    command("vscode", "VS Code", `code --add-mcp ${quoted(code, windows)}`),
    {
      id: "gemini",
      name: "Gemini CLI",
      runs: false,
      location: path(".gemini", "settings.json"),
      snippet: servers,
    },
    command("devin", "Devin Desktop", `devin mcp add -s user ${SERVER} -- ${line}`),
    command("opencode", "OpenCode", `opencode mcp add ${SERVER} --global -- ${line}`),
    { id: "other", name: "Other", runs: false, snippet: servers },
  ];
}

export function clientTitle(client: Client): string {
  return client.id === "other" ? t("another AI") : client.name;
}

export function instruction(client: Client): string {
  if (client.runs) return t("Run this once in Terminal:");
  if (client.location) return t("Add this to %@ and restart the app:", client.location);
  return t("Most apps take an MCP server in this form (command and arguments):");
}
