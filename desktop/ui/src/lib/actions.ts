import { fields, number, rows, text } from "./read";

export type SendAction = { plugin: string; hook: number; label: string };
export type MeetingSend = {
  state: "pending" | "sent" | "error";
  error?: string | undefined;
  detail?: string | undefined;
};

function actions(listed: unknown, event: string): SendAction[] {
  const found = rows(fields(listed)["plugins"])
    .filter((plugin) => plugin["status"] === "enabled")
    .flatMap((plugin) => {
      const name = text(plugin["name"]) ?? "";
      const hooks = rows(plugin["hooks"]).filter((hook) => hook["event"] === event);
      return hooks.map((hook) => ({
        plugin: name,
        hook: number(hook["index"]) ?? 0,
        label: text(hook["label"]) || name,
      }));
    });
  return found.sort((first, second) => first.label.localeCompare(second.label));
}

export function taskActions(listed: unknown): SendAction[] {
  return actions(listed, "task.send");
}

export function meetingActions(listed: unknown): SendAction[] {
  return actions(listed, "meeting.send");
}

export function taskKey(action: SendAction): string {
  return `send-${action.plugin}-${action.hook}`;
}

export function meetingKey(action: SendAction): string {
  return `meeting-send-${action.plugin}-${action.hook}`;
}

export function readSends(meta: unknown): Record<string, MeetingSend> {
  const sends: Record<string, MeetingSend> = {};
  for (const [plugin, value] of Object.entries(fields(fields(meta)["sends"]))) {
    const state = fields(value)["state"];
    if (state !== "pending" && state !== "sent" && state !== "error") continue;
    sends[plugin] = { state, error: text(fields(value)["error"]), detail: text(fields(value)["detail"]) };
  }
  return sends;
}
