import {
  AppWindow,
  BellRing,
  Calendar,
  type IconNode,
  Keyboard,
  ScreenShare,
  SquareTerminal,
  Volume2,
} from "lucide";
import { t } from "../lib/l10n";
import { type Fields, text } from "../lib/read";

export type Check = {
  id: string;
  name: string;
  purpose: string;
  icon: IconNode;
  state: "allowed" | "denied" | "undecided" | "disabled";
  note?: string | undefined;
};
const OPTIONAL = new Set(["tray", "screen", "shortcut", "notifications"]);

export function needsAttention(rows: Fields[]): boolean {
  return rows.some(
    (row) =>
      (row["state"] === "denied" && !OPTIONAL.has(text(row["id"]) ?? "")) || row["state"] === "undecided",
  );
}

function known(): Record<string, Pick<Check, "name" | "purpose" | "icon">> {
  return {
    pipeline: {
      name: "Pipeline",
      purpose: t("Transcription, summaries and search"),
      icon: SquareTerminal,
    },
    audio: { name: t("Audio"), purpose: t("Your microphone and what the others say"), icon: Volume2 },
    calendar: { name: t("Calendars"), purpose: t("Meeting title and participants"), icon: Calendar },
    notifications: {
      name: t("Notifications"),
      purpose: t("“Record this meeting?” and notices"),
      icon: BellRing,
    },
    shortcut: { name: t("Global shortcut"), purpose: t("Opens the notes from any app"), icon: Keyboard },
    tray: { name: t("Tray icon"), purpose: t("Tácito's menu, always at hand"), icon: AppWindow },
    screen: {
      name: t("Screen recording"),
      purpose: t("Only for “Audio + screen” and screenshots from the notes"),
      icon: ScreenShare,
    },
  };
}

export function readChecks(rows: Fields[]): Check[] {
  const names = known();
  return rows.flatMap((row) => {
    const id = text(row["id"]) ?? "";
    const name = names[id];
    if (!name) return [];
    return [
      { id, ...name, state: (text(row["state"]) ?? "denied") as Check["state"], note: text(row["note"]) },
    ];
  });
}
